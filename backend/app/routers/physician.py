"""Physician endpoints: care plans (FR-02, FR-04), limits (FR-12), instruction rules (FR-13),
delivered patient data (FR-03)."""
from __future__ import annotations

from datetime import date, datetime, timedelta, timezone
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, Response, status

from ..config import Settings
from ..deps import get_repo, get_settings, physician_user
from ..models import CarePlanIn, CarePlanOut, CarePlanPatch, Rule, RuleIn, RulePatch, Thresholds, ThresholdsIn
from ..repo import Repo, User, utcnow
from ..services import delivery
from .common import plan_out, supervised_link

router = APIRouter(prefix="/api/v1", tags=["physician"])


def _today(s: Settings) -> date:
    return datetime.now(s.timezone).date()


# ---------------- care plans ----------------
@router.post("/physician/patients", response_model=CarePlanOut, status_code=status.HTTP_201_CREATED)
def register_patient(plan: CarePlanIn, user: User = Depends(physician_user), repo: Repo = Depends(get_repo),
                     s: Settings = Depends(get_settings)) -> CarePlanOut:
    """FR-02: create a care plan and a one-time code (valid 7 days) for a new patient."""
    if plan.care_end and plan.care_end < _today(s):
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, {"code": "end_in_past", "message": "The care period cannot end in the past."})
    link, code = repo.create_care_plan(user.id, plan)
    repo.audit(user.id, "care_plan.create", "care_links", str(link.id), plan.model_dump(mode="json"))
    return plan_out(link, code)


@router.get("/physician/patients", response_model=list[CarePlanOut])
def my_patients(user: User = Depends(physician_user), repo: Repo = Depends(get_repo), s: Settings = Depends(get_settings)) -> list[CarePlanOut]:
    today = _today(s)
    out = []
    for link in repo.links_of_physician(user.id):
        if link.status == "active" and link.care_end and link.care_end < today:  # FR-04: automatic end
            link.status, link.ended_by, link.ended_at = "ended", "expiry", utcnow()
            repo.update_link(link)
            repo.audit(None, "care_plan.expire", "care_links", str(link.id), {})
        out.append(plan_out(link))
    return out


@router.patch("/links/{link_id}", response_model=CarePlanOut)
def change_care_plan(link_id: UUID, patch: CarePlanPatch, user: User = Depends(physician_user), repo: Repo = Depends(get_repo),
                     s: Settings = Depends(get_settings)) -> CarePlanOut:
    """FR-04: change period, schedule or price, or end the plan. A new price needs the patient's acceptance."""
    link = repo.get_link(link_id)
    if link is None or link.physician_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, {"code": "not_found", "message": "Care plan not found."})
    if link.status == "ended":
        raise HTTPException(status.HTTP_409_CONFLICT, {"code": "ended", "message": "This care plan has already ended."})
    changes = patch.model_dump(mode="json", exclude_unset=True)
    if patch.end_now:
        link.status, link.ended_by, link.ended_at = "ended", "physician", utcnow()
    if "care_end" in changes:
        if patch.care_end and patch.care_end < _today(s):
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, {"code": "end_in_past", "message": "The care period cannot end in the past."})
        link.care_end = patch.care_end
    if patch.delivery is not None:
        link.delivery = patch.delivery
    if patch.critical_bypass is not None:
        link.critical_bypass = patch.critical_bypass
    if patch.price is not None and patch.price != link.price:
        link.price, link.price_accepted_at = patch.price, None
    repo.update_link(link)
    repo.audit(user.id, "care_plan.update", "care_links", str(link.id), changes)
    if link.patient_id:
        repo.notify(link.patient_id, "care_plan_changed", {"link_id": str(link.id), "changes": list(changes)})
    return plan_out(link)


# ---------------- limits (FR-12) ----------------
@router.put("/patients/{patient_id}/thresholds", response_model=Thresholds)
def set_limits(patient_id: UUID, body: ThresholdsIn, user: User = Depends(physician_user), repo: Repo = Depends(get_repo),
               s: Settings = Depends(get_settings)) -> Thresholds:
    supervised_link(repo, user, patient_id, _today(s))
    saved = repo.save_thresholds(patient_id, user.id, body)
    repo.audit(user.id, "thresholds.set", "alert_thresholds", str(patient_id), {"version": saved.version, **body.model_dump()})
    return saved


@router.get("/patients/{patient_id}/thresholds")
def get_limits(patient_id: UUID, user: User = Depends(physician_user), repo: Repo = Depends(get_repo),
               s: Settings = Depends(get_settings)) -> dict:
    supervised_link(repo, user, patient_id, _today(s))
    t = repo.get_thresholds(patient_id)
    return {"thresholds": t.model_dump() if t else None, "warning": None if t else "Limits not set"}


# ---------------- instruction rules (FR-13) ----------------
@router.get("/patients/{patient_id}/instruction-rules", response_model=list[Rule])
def list_rules(patient_id: UUID, user: User = Depends(physician_user), repo: Repo = Depends(get_repo),
               s: Settings = Depends(get_settings)) -> list[Rule]:
    supervised_link(repo, user, patient_id, _today(s))
    return repo.list_rules(patient_id, active_only=False)


@router.post("/patients/{patient_id}/instruction-rules", response_model=Rule, status_code=status.HTTP_201_CREATED)
def create_rule(patient_id: UUID, body: RuleIn, user: User = Depends(physician_user), repo: Repo = Depends(get_repo),
                s: Settings = Depends(get_settings)) -> Rule:
    supervised_link(repo, user, patient_id, _today(s))
    rule = repo.save_rule(patient_id, user.id, body)
    repo.audit(user.id, "rule.create", "instruction_rules", str(rule.id), body.model_dump(mode="json"))
    return rule


@router.patch("/patients/{patient_id}/instruction-rules/{rule_id}", response_model=Rule)
def change_rule(patient_id: UUID, rule_id: UUID, body: RulePatch, user: User = Depends(physician_user),
                repo: Repo = Depends(get_repo), s: Settings = Depends(get_settings)) -> Rule:
    supervised_link(repo, user, patient_id, _today(s))
    old = repo.get_rule(rule_id)
    if old is None or old.patient_id != patient_id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, {"code": "not_found", "message": "Rule not found."})
    merged = RuleIn(**{**old.model_dump(include=set(RuleIn.model_fields)), **body.model_dump(exclude_unset=True)})
    new = repo.save_rule(patient_id, user.id, merged, replaces=old)
    repo.audit(user.id, "rule.update", "instruction_rules", str(new.id), {"replaces": str(old.id), "version": new.version})
    return new


@router.delete("/patients/{patient_id}/instruction-rules/{rule_id}", status_code=status.HTTP_204_NO_CONTENT, response_class=Response)
def delete_rule(patient_id: UUID, rule_id: UUID, user: User = Depends(physician_user), repo: Repo = Depends(get_repo),
                s: Settings = Depends(get_settings)) -> Response:
    supervised_link(repo, user, patient_id, _today(s))
    rule = repo.get_rule(rule_id)
    if rule is None or rule.patient_id != patient_id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, {"code": "not_found", "message": "Rule not found."})
    repo.delete_rule(rule)
    repo.audit(user.id, "rule.delete", "instruction_rules", str(rule.id), {})
    return Response(status_code=status.HTTP_204_NO_CONTENT)


# ---------------- delivered data (FR-03) ----------------
@router.get("/patients/{patient_id}/readings")
def patient_readings(patient_id: UUID, days: int = Query(7, ge=1, le=90), user: User = Depends(physician_user),
                     repo: Repo = Depends(get_repo), s: Settings = Depends(get_settings)) -> dict:
    """Entries the physician has received so far, following the delivery schedule."""
    link = supervised_link(repo, user, patient_id, _today(s))
    now = utcnow()
    items = repo.readings(patient_id, now - timedelta(days=days), now + timedelta(minutes=5))
    visible = [r.out for r in items
               if delivery.visible_to_physician(r.out.created_at, r.is_critical, link.delivery, link.critical_bypass, now)]
    nxt = delivery.next_delivery_time(link.delivery, now, s.timezone)
    return {"readings": [v.model_dump(mode="json") for v in sorted(visible, key=lambda x: x.measured_at, reverse=True)],
            "waiting_for_next_delivery": len(items) - len(visible), "next_delivery": nxt.isoformat() if nxt else None}
