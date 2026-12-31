"""Data access.

`Repo` is the interface used by the API. `MemoryRepo` keeps everything in memory (tests and
local demo); `PostgresRepo` (pg_repo.py) stores data in Supabase PostgreSQL (supabase/migrations).
The backend checks permissions itself (FR-04); row-level security in the database is the
second line of defence for any direct access with a user's token (NFR-06).
"""
from __future__ import annotations

import secrets
import string
from dataclasses import dataclass, field, replace
from datetime import date, datetime, timedelta, timezone
from typing import Optional, Protocol
from uuid import UUID, uuid4

from .models import (Advice, AdviceDraft, CarePlanIn, Context, DeliveryIn, Listing, ListingIn, PriceIn, RangeFlag, ReadingIn, ReadingOut, Role,
                     Rule, RuleIn, Source, Suggestion, SuggestionDraft, Therapy, TherapyIn, Thresholds, ThresholdsIn, Unit, AlertOut)
from .services.validation import CheckedReading

CODE_ALPHABET = "".join(c for c in string.ascii_uppercase + string.digits if c not in "O0I1")  # easy to read aloud


SUGGESTION_LIFETIME = timedelta(days=14)  # SRS Appendix B


def new_code() -> str:
    return "".join(secrets.choice(CODE_ALPHABET) for _ in range(8))


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


@dataclass
class User:
    id: UUID
    role: Role
    name: str
    workplace: Optional[str] = None  # physicians, from sign-up


@dataclass
class Link:
    id: UUID
    physician_id: UUID
    patient_name: str
    status: str = "pending"
    patient_id: Optional[UUID] = None
    care_start: date = field(default_factory=date.today)
    care_end: Optional[date] = None
    delivery: DeliveryIn = field(default_factory=DeliveryIn)
    critical_bypass: bool = True
    price: Optional[PriceIn] = None
    price_accepted_at: Optional[datetime] = None
    linked_at: Optional[datetime] = None
    ended_at: Optional[datetime] = None
    ended_by: Optional[str] = None

    def is_active(self, today: date) -> bool:
        return self.status == "active" and (self.care_end is None or self.care_end >= today)


@dataclass
class Code:
    code: str
    physician_id: UUID
    link_id: UUID
    expires_at: datetime
    used_by: Optional[UUID] = None
    used_at: Optional[datetime] = None


@dataclass
class CareRequest:
    """A patient asks a physician for care."""
    id: UUID
    patient_id: UUID
    physician_id: UUID
    message: Optional[str]
    created_at: datetime
    status: str = "waiting"
    code: Optional[str] = None


@dataclass
class Food:
    """One row of the Palestinian food carbohydrate table (FR-07)."""
    id: UUID
    name_ar: str
    name_en: str
    portion: str
    carbs_g: float


@dataclass
class StoredReading:
    out: ReadingOut
    patient_id: UUID
    is_critical: bool


@dataclass
class EntryInfo:
    created_at: datetime
    measured_at: datetime
    is_critical: bool
    open_alerts: int


@dataclass
class Overview:
    """What the patient list needs to know about one patient (FR-16)."""
    has_limits: bool = False
    entries: list[EntryInfo] = field(default_factory=list)


class Repo(Protocol):
    def get_user(self, user_id: UUID) -> Optional[User]: ...
    def create_profile(self, user_id: UUID, email: str, role: Role, name: str, language: str,
                       specialty: Optional[str] = None, workplace: Optional[str] = None) -> User: ...
    def create_care_plan(self, physician_id: UUID, plan: CarePlanIn) -> tuple[Link, Code]: ...
    def get_link(self, link_id: UUID) -> Optional[Link]: ...
    def links_of_physician(self, physician_id: UUID) -> list[Link]: ...
    def active_link_of_patient(self, patient_id: UUID, today: date) -> Optional[Link]: ...
    def update_link(self, link: Link) -> Link: ...
    def get_code(self, code: str) -> Optional[Code]: ...
    def use_code(self, code: Code, patient_id: UUID) -> None: ...
    def listings(self) -> list[Listing]: ...
    def get_listing(self, physician_id: UUID) -> Optional[Listing]: ...
    def save_listing(self, physician_id: UUID, data: ListingIn) -> Listing: ...
    def approve_listing(self, physician_id: UUID, approved: bool) -> None: ...
    def add_request(self, patient_id: UUID, physician_id: UUID, message: Optional[str]) -> Optional[CareRequest]:
        """None if the patient has an open request already."""
        ...
    def last_request(self, patient_id: UUID) -> Optional[CareRequest]: ...
    def request_by_code(self, code: str) -> Optional[CareRequest]: ...
    def waiting_requests(self, physician_id: UUID) -> list[CareRequest]:
        """Oldest first."""
        ...
    def change_request(self, request_id: UUID, old: str, new: str, code: Optional[str] = None) -> Optional[CareRequest]:
        """None if it is no longer in the status `old`."""
        ...
    def add_consent(self, user_id: UUID, type_: str, text_version: str) -> UUID: ...
    def has_consent(self, user_id: UUID, type_: str) -> bool: ...
    def withdraw_consent(self, user_id: UUID, type_: str) -> None: ...
    def get_thresholds(self, patient_id: UUID) -> Optional[Thresholds]: ...
    def save_thresholds(self, patient_id: UUID, physician_id: UUID, t: ThresholdsIn) -> Thresholds: ...
    def list_rules(self, patient_id: UUID, active_only: bool = True) -> list[Rule]: ...
    def get_rule(self, rule_id: UUID) -> Optional[Rule]: ...
    def save_rule(self, patient_id: UUID, physician_id: UUID, data: RuleIn, replaces: Optional[Rule] = None) -> Rule: ...
    def delete_rule(self, rule: Rule) -> None: ...
    def save_reading(self, patient_id: UUID, entry: ReadingIn, checked: CheckedReading, alerts: list[AlertOut]) -> StoredReading: ...
    def readings(self, patient_id: UUID, start: datetime, end: datetime) -> list[StoredReading]: ...
    def review_alerts(self, patient_id: UUID, reading_id: UUID) -> bool: ...
    def overview(self, patient_ids: list[UUID], since: datetime) -> dict[UUID, "Overview"]: ...
    def saved_report(self, patient_id: UUID, start: date, end: date, language: str) -> Optional[tuple[list, Optional[str]]]: ...
    def save_report(self, patient_id: UUID, start: date, end: date, language: str, rows: list, summary: str) -> None: ...
    def add_drafts(self, patient_id: UUID, physician_id: UUID, drafts: list[AdviceDraft]) -> None:
        """Replaces the drafts that still wait for a decision."""
        ...
    def list_advice(self, patient_id: UUID, physician_id: UUID, statuses: tuple[str, ...]) -> list[Advice]: ...
    def decide_advice(self, advice_id: UUID, patient_id: UUID, physician_id: UUID, old: str, new: str,
                      message: Optional[str]) -> Optional[Advice]:
        """None if there is no such advice in the status `old`, so that it is decided only once."""
        ...
    def therapy(self, patient_id: UUID) -> list[Therapy]:
        """Every version of ICR and ISF, newest first."""
        ...
    def save_therapy(self, patient_id: UUID, physician_id: UUID, t: TherapyIn) -> Optional[Therapy]:
        """A new version. Pending suggestions for a changed value are superseded. None if `t.version` is not the newest."""
        ...
    def pending_suggestions(self, patient_ids: list[UUID]) -> list[Suggestion]:
        """Expires those older than 14 days first."""
        ...
    def last_rejections(self, patient_id: UUID) -> dict[str, datetime]: ...
    def add_suggestion(self, patient_id: UUID, draft: SuggestionDraft) -> bool:
        """False if one is already pending for this parameter (FR-SUG-001)."""
        ...
    def decide_suggestion(self, suggestion_id: UUID, patient_id: UUID, physician_id: UUID, value: Optional[float],
                          note: Optional[str]) -> Optional[Suggestion]:
        """A value approves and creates a new therapy version, None rejects. Returns None if it is no longer pending."""
        ...
    def cancel_suggestions(self, patient_id: UUID) -> None: ...
    def list_foods(self) -> list[Food]: ...
    def audit(self, actor_id: Optional[UUID], action: str, entity: str, entity_id: Optional[str], details: dict) -> None: ...
    def notify(self, user_id: UUID, type_: str, payload: dict, id_: Optional[UUID] = None, at: Optional[datetime] = None) -> None:
        """Does nothing if a notification with this id exists already."""
        ...
    def list_notifications(self, user_id: UUID, limit: int) -> list[dict]:
        """Newest first: id, type, payload, created_at, read_at."""
        ...
    def read_notifications(self, user_id: UUID, ids: list[UUID]) -> None: ...


# ---------------------------------------------------------------------------
class MemoryRepo:
    """In-memory implementation used by the tests and for running the API without Supabase."""

    def __init__(self) -> None:
        self.users: dict[UUID, User] = {}
        self.links: dict[UUID, Link] = {}
        self.codes: dict[str, Code] = {}
        self.consents: list[dict] = []
        self.thresholds: dict[UUID, list[Thresholds]] = {}
        self.rules: dict[UUID, Rule] = {}
        self.superseded: set[UUID] = set()
        self.stored: list[StoredReading] = []
        self.linked: list[dict] = []
        self.foods: list[Food] = []
        self.audit_log: list[dict] = []
        self.notifications: list[dict] = []
        self.reports: dict[tuple, tuple[list, Optional[str]]] = {}
        self.advice: list[Advice] = []
        self.therapies: dict[UUID, list[Therapy]] = {}
        self.suggestions: list[Suggestion] = []
        self.listing: dict[UUID, Listing] = {}
        self.requests: list[CareRequest] = []

    # users
    def add_user(self, role: Role, name: str, user_id: Optional[UUID] = None) -> User:
        u = User(user_id or uuid4(), role, name)
        self.users[u.id] = u
        return u

    def get_user(self, user_id: UUID) -> Optional[User]:
        return self.users.get(user_id)

    def create_profile(self, user_id: UUID, email: str, role: Role, name: str, language: str,
                       specialty: Optional[str] = None, workplace: Optional[str] = None) -> User:
        user = self.add_user(role, name, user_id)
        user.workplace = workplace
        return user

    # search for a physician
    def listings(self) -> list[Listing]:
        return list(self.listing.values())

    def get_listing(self, physician_id: UUID) -> Optional[Listing]:
        return self.listing.get(physician_id)

    def save_listing(self, physician_id: UUID, data: ListingIn) -> Listing:
        old = self.listing.get(physician_id)
        self.listing[physician_id] = Listing(**data.model_dump(), physician_id=physician_id, name=self.users[physician_id].name,
                                             approved=bool(old and old.approved))
        return self.listing[physician_id]

    def approve_listing(self, physician_id: UUID, approved: bool) -> None:
        self.listing[physician_id].approved = approved

    def add_request(self, patient_id: UUID, physician_id: UUID, message: Optional[str]) -> Optional[CareRequest]:
        if any(r.patient_id == patient_id and r.status in ("waiting", "accepted") for r in self.requests):
            return None
        self.requests.append(CareRequest(uuid4(), patient_id, physician_id, message, utcnow()))
        return replace(self.requests[-1])

    def last_request(self, patient_id: UUID) -> Optional[CareRequest]:
        return next((replace(r) for r in reversed(self.requests) if r.patient_id == patient_id), None)

    def request_by_code(self, code: str) -> Optional[CareRequest]:
        return next((replace(r) for r in self.requests if r.code == code), None)

    def waiting_requests(self, physician_id: UUID) -> list[CareRequest]:
        return [replace(r) for r in self.requests if r.physician_id == physician_id and r.status == "waiting"]

    def change_request(self, request_id: UUID, old: str, new: str, code: Optional[str] = None) -> Optional[CareRequest]:
        for r in self.requests:
            if r.id == request_id and r.status == old:
                r.status, r.code = new, code or r.code
                return replace(r)
        return None

    # care plans
    def create_care_plan(self, physician_id: UUID, plan: CarePlanIn) -> tuple[Link, Code]:
        link = Link(id=uuid4(), physician_id=physician_id, patient_name=plan.patient_name, care_end=plan.care_end,
                    delivery=plan.delivery, critical_bypass=plan.critical_bypass, price=plan.price)
        self.links[link.id] = link
        code = new_code()
        while code in self.codes:
            code = new_code()
        c = Code(code, physician_id, link.id, utcnow() + timedelta(days=7))
        self.codes[code] = c
        return link, c

    def get_link(self, link_id: UUID) -> Optional[Link]:
        return self.links.get(link_id)

    def links_of_physician(self, physician_id: UUID) -> list[Link]:
        return [l for l in self.links.values() if l.physician_id == physician_id]

    def active_link_of_patient(self, patient_id: UUID, today: date) -> Optional[Link]:
        for l in self.links.values():
            if l.patient_id == patient_id and l.is_active(today):
                return l
        return None

    def update_link(self, link: Link) -> Link:
        self.links[link.id] = link
        return link

    def get_code(self, code: str) -> Optional[Code]:
        return self.codes.get(code)

    def use_code(self, code: Code, patient_id: UUID) -> None:
        code.used_by, code.used_at = patient_id, utcnow()

    def add_consent(self, user_id: UUID, type_: str, text_version: str) -> UUID:
        cid = uuid4()
        self.consents.append({"id": cid, "user_id": user_id, "type": type_, "text_version": text_version, "given_at": utcnow()})
        return cid

    def has_consent(self, user_id: UUID, type_: str) -> bool:
        return any(c["user_id"] == user_id and c["type"] == type_ and not c.get("withdrawn_at") for c in self.consents)

    def withdraw_consent(self, user_id: UUID, type_: str) -> None:
        for c in self.consents:
            if c["user_id"] == user_id and c["type"] == type_ and not c.get("withdrawn_at"):
                c["withdrawn_at"] = utcnow()

    # limits
    def get_thresholds(self, patient_id: UUID) -> Optional[Thresholds]:
        versions = self.thresholds.get(patient_id)
        return versions[-1] if versions else None

    def save_thresholds(self, patient_id: UUID, physician_id: UUID, t: ThresholdsIn) -> Thresholds:
        versions = self.thresholds.setdefault(patient_id, [])
        saved = Thresholds(**t.model_dump(), version=len(versions) + 1)
        versions.append(saved)
        return saved

    # instruction rules (versioned: a change creates a new version and switches the old one off)
    def list_rules(self, patient_id: UUID, active_only: bool = True) -> list[Rule]:
        return [r for r in self.rules.values() if r.patient_id == patient_id and (r.active or not active_only)
                and r.id not in self.superseded]

    def get_rule(self, rule_id: UUID) -> Optional[Rule]:
        return self.rules.get(rule_id)

    def save_rule(self, patient_id: UUID, physician_id: UUID, data: RuleIn, replaces: Optional[Rule] = None) -> Rule:
        version = (replaces.version + 1) if replaces else 1
        rule = Rule(id=uuid4(), patient_id=patient_id, physician_id=physician_id, version=version, set_at=utcnow(), **data.model_dump())
        if replaces:
            self.superseded.add(replaces.id)
        self.rules[rule.id] = rule
        return rule

    def delete_rule(self, rule: Rule) -> None:
        self.superseded.add(rule.id)

    # readings
    def save_reading(self, patient_id: UUID, entry: ReadingIn, checked: CheckedReading, alerts: list[AlertOut]) -> StoredReading:
        now = utcnow()
        out = ReadingOut(id=uuid4(), value_mgdl=checked.value_mgdl, range_flag=checked.range_flag, original_unit=checked.original_unit,
                         context=checked.context, meal_name=checked.meal_name, source=entry.source, measured_at=entry.measured_at, created_at=now, alerts=alerts,
                         meals=entry.meals, exercise=entry.exercise, insulin=entry.insulin, notes=entry.notes)
        s = StoredReading(out, patient_id, any(a.severity.value == "critical" for a in alerts))
        self.stored.append(s)
        self.linked.append({"reading_id": out.id, "meals": [m.model_dump() for m in entry.meals],
                            "exercise": entry.exercise.model_dump() if entry.exercise else None,
                            "insulin": [i.model_dump() for i in entry.insulin],
                            "notes": entry.notes.model_dump() if entry.notes else None})
        return s

    def readings(self, patient_id: UUID, start: datetime, end: datetime) -> list[StoredReading]:
        return [s for s in self.stored if s.patient_id == patient_id and start <= s.out.measured_at < end]

    def review_alerts(self, patient_id: UUID, reading_id: UUID) -> bool:
        for s in self.stored:
            if s.patient_id == patient_id and s.out.id == reading_id:
                for a in s.out.alerts:
                    a.reviewed = True
                return True
        return False

    def overview(self, patient_ids: list[UUID], since: datetime) -> dict[UUID, Overview]:
        out = {p: Overview(has_limits=p in self.thresholds) for p in patient_ids}
        for s in self.stored:
            if s.patient_id in out and s.out.measured_at >= since:
                out[s.patient_id].entries.append(EntryInfo(s.out.created_at, s.out.measured_at, s.is_critical,
                                                           sum(not a.reviewed for a in s.out.alerts)))
        return out

    # reports
    def saved_report(self, patient_id, start, end, language):
        return self.reports.get((patient_id, start, end, language))

    def save_report(self, patient_id, start, end, language, rows, summary) -> None:
        self.reports[(patient_id, start, end, language)] = (rows, summary)

    # lifestyle advice
    def add_drafts(self, patient_id, physician_id, drafts) -> None:
        for a in self.list_advice(patient_id, physician_id, ("draft",)):
            a.status = "superseded"
        self.advice += [Advice(**d.model_dump(), id=uuid4(), patient_id=patient_id, physician_id=physician_id, created_at=utcnow())
                        for d in drafts]

    def list_advice(self, patient_id, physician_id, statuses) -> list[Advice]:
        return [a for a in self.advice if a.patient_id == patient_id and a.physician_id == physician_id and a.status in statuses]

    def decide_advice(self, advice_id, patient_id, physician_id, old, new, message) -> Optional[Advice]:
        for a in self.list_advice(patient_id, physician_id, (old,)):
            if a.id == advice_id:
                a.status, a.message, a.decided_at = new, message or a.message, utcnow()
                return a
        return None

    # ICR / ISF
    def therapy(self, patient_id) -> list[Therapy]:
        return self.therapies.get(patient_id, [])[::-1]

    def _new_therapy(self, patient_id, physician_id, icr, isf) -> Therapy:
        versions = self.therapies.setdefault(patient_id, [])
        versions.append(Therapy(version=len(versions) + 1, icr=icr, isf=isf, physician_name=self.users[physician_id].name, approved_at=utcnow()))
        return versions[-1]

    def save_therapy(self, patient_id, physician_id, t) -> Optional[Therapy]:
        old = next(iter(self.therapy(patient_id)), None)
        if t.version != (old.version if old else 0):
            return None
        for s in self.pending_suggestions([patient_id]):
            if getattr(t, s.parameter) != s.current_value:
                s.status = "superseded"
        return self._new_therapy(patient_id, physician_id, t.icr, t.isf)

    def pending_suggestions(self, patient_ids) -> list[Suggestion]:
        found = [s for s in self.suggestions if s.patient_id in patient_ids and s.status == "pending_approval"]
        for s in found:
            if s.created_at < utcnow() - SUGGESTION_LIFETIME:
                s.status = "expired"
        return [s for s in found if s.status == "pending_approval"]

    def last_rejections(self, patient_id) -> dict[str, datetime]:
        return {s.parameter: s.reviewed_at for s in sorted((s for s in self.suggestions if s.patient_id == patient_id and s.status == "rejected"),
                                                           key=lambda s: s.reviewed_at)}

    def add_suggestion(self, patient_id, draft) -> bool:
        if any(s.parameter == draft.parameter for s in self.pending_suggestions([patient_id])):
            return False
        self.suggestions.append(Suggestion(**draft.model_dump(), id=uuid4(), patient_id=patient_id, created_at=utcnow()))
        return True

    def decide_suggestion(self, suggestion_id, patient_id, physician_id, value, note) -> Optional[Suggestion]:
        s = next((s for s in self.pending_suggestions([patient_id]) if s.id == suggestion_id), None)
        if s is None:
            return None
        s.status, s.approved_value, s.note, s.reviewed_at = "rejected" if value is None else "approved", value, note, utcnow()
        if value is not None:
            now = self.therapy(patient_id)[0]
            self._new_therapy(patient_id, physician_id, **{"icr": now.icr, "isf": now.isf, s.parameter: value})
        return s

    def cancel_suggestions(self, patient_id) -> None:
        for s in self.pending_suggestions([patient_id]):
            s.status = "cancelled"

    # food table
    def add_food(self, name_ar: str, name_en: str, portion: str, carbs_g: float) -> Food:
        f = Food(uuid4(), name_ar, name_en, portion, carbs_g)
        self.foods.append(f)
        return f

    def list_foods(self) -> list[Food]:
        return list(self.foods)

    # audit and notifications
    def audit(self, actor_id, action, entity, entity_id, details) -> None:
        self.audit_log.append({"actor_id": actor_id, "action": action, "entity": entity, "entity_id": entity_id, "details": details, "at": utcnow()})

    def notify(self, user_id: UUID, type_: str, payload: dict, id_: Optional[UUID] = None, at: Optional[datetime] = None) -> None:
        if id_ is None or all(n["id"] != id_ for n in self.notifications):
            self.notifications.append({"id": id_ or uuid4(), "user_id": user_id, "type": type_, "payload": payload,
                                       "created_at": at or utcnow(), "read_at": None})

    def list_notifications(self, user_id: UUID, limit: int) -> list[dict]:
        mine = [n for n in reversed(self.notifications) if n["user_id"] == user_id]
        return sorted(mine, key=lambda n: n["created_at"], reverse=True)[:limit]

    def read_notifications(self, user_id: UUID, ids: list[UUID]) -> None:
        for n in self.notifications:
            if n["user_id"] == user_id and n["id"] in ids and n["read_at"] is None:
                n["read_at"] = utcnow()
