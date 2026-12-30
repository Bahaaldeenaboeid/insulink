"""Patient endpoints: record a reading (FR-05 – FR-10, FR-12, FR-13), timeline (FR-11), join a physician (FR-03)."""
from __future__ import annotations

from datetime import date, datetime, timedelta, timezone

from fastapi import APIRouter, Depends, HTTPException, Query, status

from ..config import Settings
from ..deps import get_repo, get_settings, patient_user
from ..models import CarePlanOut, CodeIn, InstructionOut, JoinIn, PlanPreviewOut, ReadingIn, ReadingOut
from ..repo import Code, Repo, User, utcnow
from ..services import delivery, rules, timeline
from ..services.validation import EntryError, check_reading
from .common import plan_out

router = APIRouter(prefix="/api/v1", tags=["patient"])


@router.post("/entries/readings", response_model=ReadingOut, status_code=status.HTTP_201_CREATED)
def create_reading(entry: ReadingIn, user: User = Depends(patient_user), repo: Repo = Depends(get_repo),
                   s: Settings = Depends(get_settings)) -> ReadingOut:
    if entry.uses_ai() and not entry.confirmed:  # BR-03: AI-filled values need the patient's confirmation
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, {"code": "confirm_required",
                            "message": "Please check the filled-in values and confirm them before saving."})
    try:
        checked = check_reading(entry, local_tz=s.timezone)
    except EntryError as e:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, {"code": e.code, "message": e.message})

    today = datetime.now(s.timezone).date()
    link = repo.active_link_of_patient(user.id, today)
    thresholds = repo.get_thresholds(user.id) if link else None
    alerts = rules.reading_alerts(checked, thresholds)

    stored = repo.save_reading(user.id, entry, checked, alerts)

    # FR-13: physician instruction rules → pop-up messages, word for word
    instructions: list[InstructionOut] = []
    if link:
        physician = repo.get_user(link.physician_id)
        for rule in rules.matching_rules(repo.list_rules(user.id), checked):
            instructions.append(InstructionOut(rule_id=rule.id, message=rule.message,
                                               physician_name=physician.name if physician else "", set_at=rule.set_at))
        # FR-03 / FR-22: critical alerts reach the physician immediately (unless switched off)
        if stored.is_critical and link.critical_bypass:
            repo.notify(link.physician_id, "critical_alert", {"patient_id": str(user.id), "reading_id": str(stored.out.id),
                                                             "alerts": [a.message for a in alerts]})
    stored.out.instructions = instructions
    repo.audit(user.id, "reading.create", "glucose_readings", str(stored.out.id),
               {"source": entry.source.value, "instructions_shown": [str(i.rule_id) for i in instructions]})
    return stored.out


@router.get("/entries/timeline")
def my_timeline(day: date = Query(..., description="YYYY-MM-DD"), user: User = Depends(patient_user),
                repo: Repo = Depends(get_repo), s: Settings = Depends(get_settings)) -> dict:
    """FR-11: one day divided into 24 hours, every entry at its hour."""
    start = datetime.combine(day, datetime.min.time(), tzinfo=s.timezone).astimezone(timezone.utc)
    items = [r.out for r in repo.readings(user.id, start, start + timedelta(days=1))]
    return {"day": day.isoformat(), "hours": timeline.day_by_hour(items, day, s.timezone)}


def _valid_code(repo: Repo, text: str) -> Code:
    code = repo.get_code(text)
    if code is None or code.used_at is not None or code.expires_at < utcnow():
        raise HTTPException(status.HTTP_409_CONFLICT, {"code": "code_invalid", "message": "This code is not valid, already used or expired."})
    return code


@router.post("/links/preview", response_model=PlanPreviewOut)
def preview_plan(body: CodeIn, _: User = Depends(patient_user), repo: Repo = Depends(get_repo)) -> PlanPreviewOut:
    """FR-03: the patient sees the physician, care period, schedule and price before accepting. Changes nothing."""
    link = repo.get_link(_valid_code(repo, body.code).link_id)
    physician = repo.get_user(link.physician_id)
    return PlanPreviewOut(physician_name=physician.name if physician else "", care_end=link.care_end, delivery=link.delivery,
                          critical_bypass=link.critical_bypass, price=link.price)


@router.post("/links/join", response_model=CarePlanOut)
def join_physician(body: JoinIn, user: User = Depends(patient_user), repo: Repo = Depends(get_repo),
                   s: Settings = Depends(get_settings)) -> CarePlanOut:
    """FR-03: the patient enters the physician's code and accepts the care plan and price."""
    code = _valid_code(repo, body.code)
    if not body.accept_plan_and_price:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, {"code": "plan_not_accepted", "message": "You must accept the care plan to join."})
    today = datetime.now(s.timezone).date()
    if repo.active_link_of_patient(user.id, today):
        raise HTTPException(status.HTTP_409_CONFLICT, {"code": "already_linked", "message": "You already have an active care plan with a physician."})
    link = repo.get_link(code.link_id)
    consent_id = repo.add_consent(user.id, "sharing", body.consent_text_version)
    now = utcnow()
    link.patient_id, link.status, link.linked_at = user.id, "active", now
    if link.price:
        link.price_accepted_at = now
    repo.update_link(link)
    repo.cancel_suggestions(user.id)  # from an earlier care period
    repo.use_code(code, user.id)
    repo.audit(user.id, "care_link.join", "care_links", str(link.id), {"consent_id": str(consent_id)})
    repo.notify(link.physician_id, "patient_joined", {"link_id": str(link.id), "patient_id": str(user.id)})
    return plan_out(link)


@router.get("/me/care-plan")
def my_care_plan(user: User = Depends(patient_user), repo: Repo = Depends(get_repo), s: Settings = Depends(get_settings)) -> dict:
    link = repo.active_link_of_patient(user.id, datetime.now(s.timezone).date())
    if link is None:
        return {"care_plan": None}
    physician = repo.get_user(link.physician_id)
    nxt = delivery.next_delivery_time(link.delivery, utcnow(), s.timezone)
    return {"care_plan": plan_out(link).model_dump(mode="json"), "physician_name": physician.name if physician else None,
            "next_delivery": nxt.isoformat() if nxt else None}


@router.get("/me/advice")
def my_advice(user: User = Depends(patient_user), repo: Repo = Depends(get_repo), s: Settings = Depends(get_settings)) -> list[dict]:
    """Only advice the current physician approved, in the physician's words. Drafts never leave the dashboard."""
    link = repo.active_link_of_patient(user.id, datetime.now(s.timezone).date())
    if link is None:
        return []
    physician = repo.get_user(link.physician_id)
    items = repo.list_advice(user.id, link.physician_id, ("approved",))
    return [{"id": str(a.id), "category": a.category, "message": a.message, "physician_name": physician.name if physician else "",
             "approved_at": a.decided_at.isoformat()} for a in sorted(items, key=lambda a: a.decided_at, reverse=True)]


@router.get("/me/therapy-settings")
def my_therapy(user: User = Depends(patient_user), repo: Repo = Depends(get_repo)) -> dict:
    """FR-21: only values a physician set or approved. Suggestions are never mentioned here (NFR-08)."""
    history = [{"icr": t.icr, "isf": t.isf, "approved_by": t.physician_name, "approved_at": t.approved_at.isoformat()} for t in repo.therapy(user.id)]
    return {"current": history[0] if history else None, "history": history[1:]}
