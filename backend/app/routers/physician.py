"""Physician endpoints: care plans (FR-02, FR-04), limits (FR-12), instruction rules (FR-13),
delivered patient data (FR-03)."""
from __future__ import annotations

from datetime import date, datetime, timedelta, timezone
from typing import Optional
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, Response, status
from fastapi.concurrency import run_in_threadpool

from ..config import Settings
from ..deps import get_ai, get_repo, get_rules, get_settings, physician_user
from ..models import Advice, AdviceDecision, AdviceIn, CarePlanIn, CarePlanOut, CarePlanPatch, PatientRow, ReportIn, ReportOut, Rule, RuleIn, RulePatch, Suggestion, SuggestionDecision, Therapy, TherapyIn, Thresholds, ThresholdsIn
from ..repo import Link, Repo, StoredReading, User, utcnow
from ..services import advice, delivery, report, therapy, unusual
from ..services.ai_client import AIServices
from .common import plan_out, supervised_link

router = APIRouter(prefix="/api/v1", tags=["physician"])


HISTORY = timedelta(days=90)
ADVICE_PERIOD = timedelta(days=14)


def _visible(repo: Repo, link: Link, start: datetime, end: datetime) -> tuple[list[StoredReading], int]:
    """Entries already delivered to the physician (FR-03), and how many still wait."""
    now = utcnow()
    items = repo.readings(link.patient_id, start, end)
    seen = [r for r in items if delivery.visible_to_physician(r.out.created_at, r.is_critical, link.delivery, link.critical_bypass, now)]
    return seen, len(items) - len(seen)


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


@router.get("/physician/patients", response_model=list[PatientRow])
def my_patients(user: User = Depends(physician_user), repo: Repo = Depends(get_repo), s: Settings = Depends(get_settings)) -> list[PatientRow]:
    """FR-16: critical patients first. Only delivered entries count, as on the dashboard."""
    today, now = _today(s), utcnow()
    links = []
    for link in repo.links_of_physician(user.id):
        if link.status == "active" and link.care_end and link.care_end < today:  # FR-04: automatic end
            link.status, link.ended_by, link.ended_at = "ended", "expiry", utcnow()
            repo.update_link(link)
            repo.cancel_suggestions(link.patient_id)
            repo.audit(None, "care_plan.expire", "care_links", str(link.id), {})
            if link.patient_id:
                repo.notify(link.patient_id, "care_plan_ended", {"link_id": str(link.id)})
        links.append(link)
    active = [l.patient_id for l in links if l.patient_id and l.is_active(today)]
    info = repo.overview(active, now - HISTORY)
    pending = [s.patient_id for s in repo.pending_suggestions(active)]
    rows = []
    for link in links:
        row = PatientRow(**plan_out(link).model_dump())
        if link.patient_id in info and link.is_active(today):
            o = info[link.patient_id]
            seen = [e for e in o.entries
                    if delivery.visible_to_physician(e.created_at, e.is_critical, link.delivery, link.critical_bypass, now)]
            row.open_alerts = sum(e.open_alerts for e in seen)
            row.pending_suggestions = pending.count(link.patient_id)
            row.last_entry_at = max((e.measured_at for e in seen), default=None)
            row.attention = ("critical" if any(e.is_critical and e.open_alerts for e in seen) else
                             "needs_review" if row.open_alerts else "stable" if o.has_limits else "limits_not_set")
        rows.append(row)
    order = {"critical": 0, "needs_review": 1, "limits_not_set": 2, "stable": 3}
    return sorted(rows, key=lambda r: (order.get(r.attention, 4), r.status == "ended", r.patient_name))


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
    if "price" in changes and patch.price != link.price:  # null removes the price
        link.price, link.price_accepted_at = patch.price, None
    repo.update_link(link)
    repo.audit(user.id, "care_plan.update", "care_links", str(link.id), changes)
    if link.patient_id:
        if link.status == "ended":
            repo.cancel_suggestions(link.patient_id)
            repo.notify(link.patient_id, "care_plan_ended", {"link_id": str(link.id)})
        elif changes:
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
    # only the current version: an older or deleted one must not come back
    old = next((r for r in repo.list_rules(patient_id, active_only=False) if r.id == rule_id), None)
    if old is None:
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
    seen, waiting = _visible(repo, link, now - timedelta(days=days), now + timedelta(minutes=5))
    visible = [r.out for r in seen]
    nxt = delivery.next_delivery_time(link.delivery, now, s.timezone)
    return {"readings": [v.model_dump(mode="json") for v in sorted(visible, key=lambda x: x.measured_at, reverse=True)],
            "waiting_for_next_delivery": waiting, "next_delivery": nxt.isoformat() if nxt else None}


@router.get("/patients/{patient_id}/unusual")
def unusual_readings(patient_id: UUID, user: User = Depends(physician_user), repo: Repo = Depends(get_repo),
                     s: Settings = Depends(get_settings)) -> dict:
    """FR-15: readings far from what is normal for this patient (Isolation Forest). Information only, not an alert."""
    link = supervised_link(repo, user, patient_id, _today(s))
    now = utcnow()
    seen, _ = _visible(repo, link, now - HISTORY, now + timedelta(minutes=5))
    ids = unusual.find([r.out for r in seen], s.timezone)
    return {"status": "not_enough_data" if ids is None else "ready", "reading_ids": [str(i) for i in ids or []]}


@router.post("/patients/{patient_id}/readings/{reading_id}/review", status_code=status.HTTP_204_NO_CONTENT, response_class=Response)
def mark_reviewed(patient_id: UUID, reading_id: UUID, user: User = Depends(physician_user), repo: Repo = Depends(get_repo),
                  s: Settings = Depends(get_settings)) -> Response:
    """FR-ANA-003: the physician has looked at the alerts of this reading."""
    supervised_link(repo, user, patient_id, _today(s))
    if not repo.review_alerts(patient_id, reading_id):
        raise HTTPException(status.HTTP_404_NOT_FOUND, {"code": "not_found", "message": "Reading not found."})
    repo.audit(user.id, "alerts.review", "glucose_readings", str(reading_id), {})
    return Response(status_code=status.HTTP_204_NO_CONTENT)


# ---------------- report of abnormal readings (FR-17, FR-18) ----------------
@router.post("/patients/{patient_id}/reports", response_model=ReportOut)
async def abnormal_report(patient_id: UUID, body: ReportIn, user: User = Depends(physician_user), repo: Repo = Depends(get_repo),
                          ai: AIServices = Depends(get_ai), s: Settings = Depends(get_settings)) -> ReportOut:
    """Every abnormal reading with what was recorded before it. The AI only words the summary; without it the report still opens."""
    start = datetime.combine(body.from_, datetime.min.time(), tzinfo=s.timezone)
    end = datetime.combine(body.to + timedelta(days=1), datetime.min.time(), tzinfo=s.timezone)

    def load():
        link = supervised_link(repo, user, patient_id, _today(s))
        seen, _ = _visible(repo, link, (start - report.LOOK_BACK).astimezone(timezone.utc), end.astimezone(timezone.utc))
        repo.audit(user.id, "report.view", "reports", str(patient_id), body.model_dump(mode="json"))
        return [r.out for r in seen], repo.has_consent(patient_id, "cross_border"), repo.saved_report(patient_id, body.from_, body.to, body.language)

    readings, consent, saved = await run_in_threadpool(load)
    rows, stats = report.build(readings, start)
    out = ReportOut(from_=body.from_, to=body.to, stats=stats, rows=rows, summary_status="nothing_to_report")
    if not rows:
        return out
    if not consent:
        out.summary_status = "no_consent"
        return out
    key = [r.model_dump(mode="json", exclude={"reviewed"}) for r in rows] + [stats.model_dump()]
    if saved and saved[1] and saved[0] == key:  # FR-REP-001: nothing new, no second AI request
        out.summary = saved[1]
    else:
        out.summary = await report.summarize(ai, rows, stats, body.language, s.timezone, s.ai_timeout_s, s.summary_prompt)
        if out.summary:
            await run_in_threadpool(repo.save_report, patient_id, body.from_, body.to, body.language, key, out.summary)
    out.summary_status = "ready" if out.summary else "unavailable"
    return out


# ---------------- lifestyle advice: the AI drafts, only the physician sends ----------------
@router.get("/patients/{patient_id}/advice", response_model=list[Advice])
def list_advice(patient_id: UUID, user: User = Depends(physician_user), repo: Repo = Depends(get_repo),
                s: Settings = Depends(get_settings)) -> list[Advice]:
    """Drafts waiting for a decision, and advice the patient sees now."""
    supervised_link(repo, user, patient_id, _today(s))
    return repo.list_advice(patient_id, user.id, ("draft", "approved"))


@router.post("/patients/{patient_id}/advice/drafts")
async def draft_advice(patient_id: UUID, body: AdviceIn, user: User = Depends(physician_user), repo: Repo = Depends(get_repo),
                       ai: AIServices = Depends(get_ai), s: Settings = Depends(get_settings)) -> dict:
    """New drafts from the abnormal readings of the last 2 weeks. The patient sees nothing until one is approved."""
    start = utcnow() - ADVICE_PERIOD

    def load():
        link = supervised_link(repo, user, patient_id, _today(s))
        seen, _ = _visible(repo, link, start - report.LOOK_BACK, utcnow() + timedelta(minutes=5))
        return [r.out for r in seen], repo.has_consent(patient_id, "cross_border")

    readings, consent = await run_in_threadpool(load)
    if not consent:
        return {"status": "no_consent"}
    rows = advice.usable(report.build(readings, start)[0])
    if not rows:
        return {"status": "no_pattern"}
    drafts = await advice.draft(ai, rows, body.language, s.timezone, s.ai_timeout_s, s.advice_prompt)
    if not drafts:
        return {"status": "unavailable" if drafts is None else "no_pattern"}

    def save():
        repo.add_drafts(patient_id, user.id, drafts)
        repo.audit(user.id, "advice.draft", "advice", str(patient_id), {"drafts": [d.draft for d in drafts]})

    await run_in_threadpool(save)
    return {"status": "ready"}


@router.post("/patients/{patient_id}/advice/{advice_id}/decision", response_model=Advice)
def decide_advice(patient_id: UUID, advice_id: UUID, body: AdviceDecision, user: User = Depends(physician_user),
                  repo: Repo = Depends(get_repo), s: Settings = Depends(get_settings)) -> Advice:
    """Approve with the exact words to send, reject, or withdraw advice sent before."""
    supervised_link(repo, user, patient_id, _today(s))
    old, new = {"approve": ("draft", "approved"), "reject": ("draft", "rejected"), "withdraw": ("approved", "withdrawn")}[body.decision]
    a = repo.decide_advice(advice_id, patient_id, user.id, old, new, body.message if new == "approved" else None)
    if a is None:
        raise HTTPException(status.HTTP_409_CONFLICT, {"code": "already_decided", "message": "This advice was already decided or replaced."})
    details = {"message": a.message, "edited": a.message != a.draft} if new == "approved" else {}
    repo.audit(user.id, f"advice.{body.decision}", "advice", str(advice_id), details)
    if new == "approved":
        repo.notify(patient_id, "advice_approved", {"advice_id": str(advice_id)})
    return a


# ---------------- ICR / ISF (FR-19 – FR-21): the rules suggest, only the physician decides ----------------
def _in_range(rules: Optional[therapy.Rules], **values: Optional[float]) -> None:
    """FR-SUG-002: the range the partner physicians set. Without signed rules there is no range to check."""
    for name, v in values.items():
        p = getattr(rules, name) if rules else None
        if p and v is not None and not p.min_value <= v <= p.max_value:
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, {"code": "outside_range",
                                "message": f"{name.upper()} must be from {p.min_value:g} to {p.max_value:g}."})


@router.get("/patients/{patient_id}/therapy")
def get_therapy(patient_id: UUID, user: User = Depends(physician_user), repo: Repo = Depends(get_repo),
                s: Settings = Depends(get_settings), rules: Optional[therapy.Rules] = Depends(get_rules)) -> dict:
    supervised_link(repo, user, patient_id, _today(s))
    return {"history": repo.therapy(patient_id), "suggestions": repo.pending_suggestions([patient_id]),
            "ranges": {n: [getattr(rules, n).min_value, getattr(rules, n).max_value] for n in ("icr", "isf")} if rules else None}


@router.put("/patients/{patient_id}/therapy", response_model=Therapy)
def set_therapy(patient_id: UUID, body: TherapyIn, user: User = Depends(physician_user), repo: Repo = Depends(get_repo),
                s: Settings = Depends(get_settings), rules: Optional[therapy.Rules] = Depends(get_rules)) -> Therapy:
    """The physician's own values, for example the first ones (BR-01)."""
    supervised_link(repo, user, patient_id, _today(s))
    _in_range(rules, icr=body.icr, isf=body.isf)
    old = next(iter(repo.therapy(patient_id)), None)
    if old and (old.version, old.icr, old.isf) == (body.version, body.icr, body.isf):
        return old
    new = repo.save_therapy(patient_id, user.id, body)
    if new is None:
        raise HTTPException(status.HTTP_409_CONFLICT, {"code": "values_changed", "message": "The values were changed meanwhile. Check them again."})
    repo.audit(user.id, "therapy.set", "therapy_settings", str(patient_id), {"version": new.version, "icr": new.icr, "isf": new.isf})
    repo.notify(patient_id, "therapy_changed", {"version": new.version})
    return new


@router.post("/patients/{patient_id}/suggestions/check")
def check_suggestions(patient_id: UUID, user: User = Depends(physician_user), repo: Repo = Depends(get_repo),
                      s: Settings = Depends(get_settings), rules: Optional[therapy.Rules] = Depends(get_rules)) -> dict:
    """FR-19: apply the signed rules to the delivered readings. Changes no value."""
    link = supervised_link(repo, user, patient_id, _today(s))
    if rules is None:
        return {"status": "rules_not_set"}
    history, limits, now = repo.therapy(patient_id), repo.get_thresholds(patient_id), utcnow()
    if not history:
        return {"status": "values_not_set"}
    if limits is None:
        return {"status": "limits_not_set"}
    start = now - timedelta(days=max(rules.icr.days, rules.isf.days)) - therapy.LOOK_BACK
    seen, _ = _visible(repo, link, start, now + timedelta(minutes=5))
    drafts = therapy.suggest([r.out for r in seen], history, limits, rules, now,
                             {x.parameter for x in repo.pending_suggestions([patient_id])}, repo.last_rejections(patient_id))
    added = [d for d in drafts if repo.add_suggestion(patient_id, d)]
    for d in added:
        repo.audit(None, "suggestion.create", "suggestions", str(patient_id), d.model_dump(mode="json", exclude={"evidence"}))
        repo.notify(user.id, "suggestion_new", {"patient_id": str(patient_id)})
    return {"status": "ready" if added else "no_change"}


@router.post("/patients/{patient_id}/suggestions/{suggestion_id}/decision", response_model=Suggestion)
def decide_suggestion(patient_id: UUID, suggestion_id: UUID, body: SuggestionDecision, user: User = Depends(physician_user),
                      repo: Repo = Depends(get_repo), s: Settings = Depends(get_settings),
                      rules: Optional[therapy.Rules] = Depends(get_rules)) -> Suggestion:
    """FR-20: approve the value sent (edited or not) or reject. Only an approval changes ICR or ISF."""
    supervised_link(repo, user, patient_id, _today(s))
    approve = body.action == "approve"
    if approve:
        parameter = next((x.parameter for x in repo.pending_suggestions([patient_id]) if x.id == suggestion_id), None)
        if parameter:
            _in_range(rules, **{parameter: body.value})
    done = repo.decide_suggestion(suggestion_id, patient_id, user.id, body.value if approve else None, body.note)
    if done is None:
        raise HTTPException(status.HTTP_409_CONFLICT, {"code": "already_decided", "message": "This was already decided or replaced."})
    details = {"parameter": done.parameter, "from": done.current_value, "suggested": done.proposed_value}
    if approve:
        details |= {"approved": done.approved_value, "edited": done.approved_value != done.proposed_value}
        repo.notify(patient_id, "therapy_changed", {})
    repo.audit(user.id, f"suggestion.{body.action}", "suggestions", str(done.id), details)
    return done
