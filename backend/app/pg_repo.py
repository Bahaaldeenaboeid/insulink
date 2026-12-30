"""PostgreSQL implementation of `Repo` for Supabase (or any PostgreSQL with the migration applied).

Use the Supabase connection string (Project settings → Database → Connection string, "Session pooler")
as DATABASE_URL. The backend connects as the database owner and checks permissions in code (FR-04);
row-level security protects any direct access with a user's token (NFR-06).
"""
from __future__ import annotations

import json
from datetime import date, datetime, timedelta, timezone
from typing import Optional
from uuid import UUID

import psycopg
from psycopg.rows import dict_row

from .models import (Advice, AdviceDraft, AlertOut, CarePlanIn, DeliveryIn, ExerciseIn, InsulinIn, Listing, ListingIn, MealIn, NoteIn, PriceIn, ReadingIn, ReadingOut,
                     Role, Rule, RuleIn, Suggestion, SuggestionDraft, Therapy, TherapyIn, Thresholds, ThresholdsIn)
from .repo import SUGGESTION_LIFETIME, CareRequest, Code, EntryInfo, Food, Link, Overview, StoredReading, User, new_code, utcnow
from .services.validation import CheckedReading


class PostgresRepo:
    def __init__(self, dsn: str) -> None:
        self.dsn = dsn

    def _conn(self) -> psycopg.Connection:
        return psycopg.connect(self.dsn, row_factory=dict_row, autocommit=True, prepare_threshold=None)

    def _one(self, sql: str, args: tuple = ()) -> Optional[dict]:
        with self._conn() as c:
            return c.execute(sql, args).fetchone()

    def _all(self, sql: str, args: tuple = ()) -> list[dict]:
        with self._conn() as c:
            return c.execute(sql, args).fetchall()

    def _exec(self, sql: str, args: tuple = ()) -> None:
        with self._conn() as c:
            c.execute(sql, args)

    # ---------------- users
    def get_user(self, user_id: UUID) -> Optional[User]:
        row = self._one("""select u.id, u.role, coalesce(p.full_name, d.full_name, u.email) as name, d.workplace
                           from users u left join patients p on p.user_id = u.id left join physicians d on d.user_id = u.id
                           where u.id = %s""", (user_id,))
        return User(row["id"], Role(row["role"]), row["name"], row["workplace"]) if row else None

    def create_profile(self, user_id: UUID, email: str, role: Role, name: str, language: str,
                       specialty: Optional[str] = None, workplace: Optional[str] = None) -> User:
        with self._conn() as c, c.transaction():
            c.execute("insert into users (id, email, role, language) values (%s,%s,%s,%s)", (user_id, email, role.value, language))
            if role == Role.patient:
                c.execute("insert into patients (user_id, full_name) values (%s,%s)", (user_id, name))
            else:
                c.execute("insert into physicians (user_id, full_name, specialty, workplace) values (%s,%s,%s,%s)",
                          (user_id, name, specialty, workplace))
        return User(user_id, role, name, workplace)

    def add_user(self, role: Role, name: str, user_id: Optional[UUID] = None) -> User:
        """Used by tests and seed scripts. In production, profiles are created at sign-up."""
        from uuid import uuid4
        uid = user_id or uuid4()
        email = f"{uid}@example.test"
        with self._conn() as c, c.transaction():
            c.execute("insert into auth.users (id, email) values (%s, %s) on conflict do nothing", (uid, email))
            c.execute("insert into users (id, email, role) values (%s, %s, %s)", (uid, email, role.value))
            table = "patients" if role == Role.patient else "physicians"
            c.execute(f"insert into {table} (user_id, full_name) values (%s, %s)", (uid, name))
        return User(uid, role, name)

    # ---------------- search for a physician
    _LISTING = "select l.*, l.approved_at is not null as approved, d.full_name as name from physician_listings l join physicians d on d.user_id = l.physician_id"

    @staticmethod
    def _request(r: Optional[dict]) -> Optional[CareRequest]:
        return CareRequest(r["id"], r["patient_id"], r["physician_id"], r["message"], r["created_at"], r["status"], r["code"]) if r else None

    def listings(self) -> list[Listing]:
        return [Listing(**r) for r in self._all(self._LISTING)]

    def get_listing(self, physician_id: UUID) -> Optional[Listing]:
        r = self._one(self._LISTING + " where l.physician_id = %s", (physician_id,))
        return Listing(**r) if r else None

    def save_listing(self, physician_id: UUID, data: ListingIn) -> Listing:
        self._exec("""insert into physician_listings (physician_id, specialty, governorate, workplace, about, listed) values (%s,%s,%s,%s,%s,%s)
                      on conflict (physician_id) do update set specialty = excluded.specialty, governorate = excluded.governorate,
                        workplace = excluded.workplace, about = excluded.about, listed = excluded.listed, updated_at = now()""",
                   (physician_id, data.specialty.value, data.governorate.value, data.workplace, data.about, data.listed))
        return self.get_listing(physician_id)

    def approve_listing(self, physician_id: UUID, approved: bool) -> None:
        self._exec("update physician_listings set approved_at = case when %s then now() end where physician_id = %s", (approved, physician_id))

    def add_request(self, patient_id: UUID, physician_id: UUID, message: Optional[str]) -> Optional[CareRequest]:
        return self._request(self._one("""insert into care_requests (patient_id, physician_id, message) values (%s,%s,%s)
            on conflict (patient_id) where status in ('waiting', 'accepted') do nothing returning *""", (patient_id, physician_id, message)))

    def last_request(self, patient_id: UUID) -> Optional[CareRequest]:
        return self._request(self._one("select * from care_requests where patient_id = %s order by created_at desc limit 1", (patient_id,)))

    def request_by_code(self, code: str) -> Optional[CareRequest]:
        return self._request(self._one("select * from care_requests where code = %s", (code,)))

    def waiting_requests(self, physician_id: UUID) -> list[CareRequest]:
        return [self._request(r) for r in self._all(
            "select * from care_requests where physician_id = %s and status = 'waiting' order by created_at", (physician_id,))]

    def change_request(self, request_id: UUID, old: str, new: str, code: Optional[str] = None) -> Optional[CareRequest]:
        return self._request(self._one("""update care_requests set status = %s, code = coalesce(%s, code), updated_at = now()
                                          where id = %s and status = %s returning *""", (new, code, request_id, old)))

    # ---------------- care plans
    @staticmethod
    def _link(r: dict) -> Link:
        delivery = DeliveryIn(mode=r["delivery_mode"], time=r["delivery_time"], weekdays=r["delivery_weekdays"])
        price = (PriceIn(amount=float(r["price_amount"]), currency=r["price_currency"], period=r["price_period"])
                 if r["price_amount"] is not None else None)
        return Link(id=r["id"], physician_id=r["physician_id"], patient_name=r["patient_name"], status=r["status"],
                    patient_id=r["patient_id"], care_start=r["care_start"], care_end=r["care_end"], delivery=delivery,
                    critical_bypass=r["critical_bypass"], price=price, price_accepted_at=r["price_accepted_at"],
                    linked_at=r["linked_at"], ended_at=r["ended_at"], ended_by=r["ended_by"])

    def create_care_plan(self, physician_id: UUID, plan: CarePlanIn) -> tuple[Link, Code]:
        p = plan.price
        with self._conn() as c, c.transaction():
            row = c.execute("""insert into care_links (physician_id, patient_name, care_end, delivery_mode, delivery_time,
                                 delivery_weekdays, critical_bypass, price_amount, price_currency, price_period)
                               values (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s) returning *""",
                            (physician_id, plan.patient_name, plan.care_end, plan.delivery.mode.value, plan.delivery.time,
                             plan.delivery.weekdays, plan.critical_bypass, p.amount if p else None,
                             p.currency if p else None, p.period.value if p else None)).fetchone()
            for _ in range(5):
                code = new_code()
                if not c.execute("select 1 from invite_codes where code = %s", (code,)).fetchone():
                    break
            crow = c.execute("insert into invite_codes (code, physician_id, link_id) values (%s,%s,%s) returning *",
                             (code, physician_id, row["id"])).fetchone()
        return self._link(row), Code(crow["code"], physician_id, row["id"], crow["expires_at"])

    def get_link(self, link_id: UUID) -> Optional[Link]:
        r = self._one("select * from care_links where id = %s", (link_id,))
        return self._link(r) if r else None

    def links_of_physician(self, physician_id: UUID) -> list[Link]:
        return [self._link(r) for r in self._all("select * from care_links where physician_id = %s order by created_at desc", (physician_id,))]

    def active_link_of_patient(self, patient_id: UUID, today: date) -> Optional[Link]:
        r = self._one("""select * from care_links where patient_id = %s and status = 'active'
                         and (care_end is null or care_end >= %s)""", (patient_id, today))
        return self._link(r) if r else None

    def update_link(self, link: Link) -> Link:
        p, d = link.price, link.delivery
        self._exec("""update care_links set patient_id=%s, status=%s, care_end=%s, delivery_mode=%s, delivery_time=%s,
                        delivery_weekdays=%s, critical_bypass=%s, price_amount=%s, price_currency=%s, price_period=%s,
                        price_accepted_at=%s, linked_at=%s, ended_at=%s, ended_by=%s, updated_at=now() where id=%s""",
                   (link.patient_id, link.status, link.care_end, d.mode.value, d.time, d.weekdays, link.critical_bypass,
                    p.amount if p else None, p.currency if p else None, p.period.value if p else None,
                    link.price_accepted_at, link.linked_at, link.ended_at, link.ended_by, link.id))
        return link

    def get_code(self, code: str) -> Optional[Code]:
        r = self._one("select * from invite_codes where code = %s", (code,))
        return Code(r["code"], r["physician_id"], r["link_id"], r["expires_at"], r["used_by"], r["used_at"]) if r else None

    def use_code(self, code: Code, patient_id: UUID) -> None:
        self._exec("update invite_codes set used_by=%s, used_at=now() where code=%s", (patient_id, code.code))

    def add_consent(self, user_id: UUID, type_: str, text_version: str) -> UUID:
        return self._one("insert into consents (user_id, type, text_version) values (%s,%s,%s) returning id",
                         (user_id, type_, text_version))["id"]

    def has_consent(self, user_id: UUID, type_: str) -> bool:
        return self._one("select 1 from consents where user_id=%s and type=%s and withdrawn_at is null limit 1", (user_id, type_)) is not None

    def withdraw_consent(self, user_id: UUID, type_: str) -> None:
        self._exec("update consents set withdrawn_at=now() where user_id=%s and type=%s and withdrawn_at is null", (user_id, type_))

    # ---------------- limits
    def get_thresholds(self, patient_id: UUID) -> Optional[Thresholds]:
        r = self._one("select * from alert_thresholds where patient_id=%s order by version desc limit 1", (patient_id,))
        if not r:
            return None
        return Thresholds(critical_low=float(r["critical_low"]), low=float(r["low"]), high=float(r["high"]),
                          critical_high=float(r["critical_high"]),
                          post_meal_high=float(r["post_meal_high"]) if r["post_meal_high"] is not None else None,
                          cv_limit=float(r["cv_limit"]) if r["cv_limit"] is not None else None, version=r["version"])

    def save_thresholds(self, patient_id: UUID, physician_id: UUID, t: ThresholdsIn) -> Thresholds:
        r = self._one("""insert into alert_thresholds (patient_id, critical_low, low, high, critical_high, post_meal_high, cv_limit, version, set_by)
                         values (%s,%s,%s,%s,%s,%s,%s,
                                 coalesce((select max(version) from alert_thresholds where patient_id=%s),0)+1, %s)
                         returning version""",
                      (patient_id, t.critical_low, t.low, t.high, t.critical_high, t.post_meal_high, t.cv_limit, patient_id, physician_id))
        return Thresholds(**t.model_dump(), version=r["version"])

    # ---------------- instruction rules (latest version of each rule group)
    @staticmethod
    def _rule(r: dict) -> Rule:
        return Rule(id=r["id"], patient_id=r["patient_id"], physician_id=r["physician_id"], condition=r["condition"],
                    value_mgdl=float(r["value_mgdl"]), context=r["context"], message=r["message"], active=r["active"],
                    version=r["version"], set_at=r["set_at"])

    def list_rules(self, patient_id: UUID, active_only: bool = True) -> list[Rule]:
        rows = self._all("""select distinct on (rule_group) * from instruction_rules where patient_id=%s
                            order by rule_group, version desc""", (patient_id,))
        return [self._rule(r) for r in rows if not r["deleted"] and (r["active"] or not active_only)]

    def get_rule(self, rule_id: UUID) -> Optional[Rule]:
        r = self._one("select * from instruction_rules where id=%s", (rule_id,))
        return self._rule(r) if r else None

    def save_rule(self, patient_id: UUID, physician_id: UUID, data: RuleIn, replaces: Optional[Rule] = None) -> Rule:
        if replaces:
            group = self._one("select rule_group from instruction_rules where id=%s", (replaces.id,))["rule_group"]
            version = replaces.version + 1
        else:
            group, version = None, 1
        r = self._one("""insert into instruction_rules (rule_group, patient_id, physician_id, condition, value_mgdl, context, message, active, version)
                         values (coalesce(%s, gen_random_uuid()),%s,%s,%s,%s,%s,%s,%s,%s) returning *""",
                      (group, patient_id, physician_id, data.condition.value, data.value_mgdl,
                       data.context.value if data.context else None, data.message, data.active, version))
        return self._rule(r)

    def delete_rule(self, rule: Rule) -> None:
        self._exec("update instruction_rules set deleted = true, active = false where rule_group = (select rule_group from instruction_rules where id=%s)", (rule.id,))

    # ---------------- readings
    def save_reading(self, patient_id: UUID, entry: ReadingIn, checked: CheckedReading, alerts: list[AlertOut]) -> StoredReading:
        src = entry.source.value
        with self._conn() as c, c.transaction():
            r = c.execute("""insert into glucose_readings (patient_id, value_mgdl, range_flag, original_unit, context, meal_name, source,
                               confirmed, extreme_confirmed, measured_at)
                             values (%s,%s,%s,%s,%s,%s,%s,true,%s,%s) returning id, created_at""",
                          (patient_id, checked.value_mgdl, checked.range_flag.value, checked.original_unit.value,
                           checked.context.value, checked.meal_name.value if checked.meal_name else None, src,
                           entry.confirmed_extreme or checked.is_extreme, entry.measured_at)).fetchone()
            rid = r["id"]
            for m in entry.meals:
                c.execute("""insert into meals (patient_id, reading_id, food_item_id, description, portion, carbs_g, carbs_basis, source, eaten_at)
                             values (%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
                          (patient_id, rid, m.food_item_id, m.description, m.portion, m.carbs_g,
                           "table" if m.food_item_id else "manual", m.source.value if m.source else src, m.eaten_at or entry.measured_at))
            if entry.exercise:
                x = entry.exercise
                c.execute("""insert into activities (patient_id, reading_id, type, duration_min, intensity, source, started_at)
                             values (%s,%s,%s,%s,%s,%s,%s)""",
                          (patient_id, rid, x.type, x.duration_min, x.intensity, x.source.value if x.source else src, x.started_at or entry.measured_at))
            for i in entry.insulin:
                c.execute("""insert into insulin_doses (patient_id, reading_id, kind, units, source, taken_at)
                             values (%s,%s,%s,%s,%s,%s)""", (patient_id, rid, i.kind, i.units, i.source.value if i.source else src, i.taken_at or entry.measured_at))
            if entry.notes:
                c.execute("""insert into notes (patient_id, reading_id, text, is_medical, source, noted_at)
                             values (%s,%s,%s,%s,%s,%s)""", (patient_id, rid, entry.notes.text, entry.notes.is_medical,
                           entry.notes.source.value if entry.notes.source else src, entry.measured_at))
            for a in alerts:
                c.execute("""insert into alerts (patient_id, reading_id, type, severity, evidence)
                             values (%s,%s,%s,%s,%s)""", (patient_id, rid, a.type, a.severity.value, json.dumps({"message": a.message})))
        out = ReadingOut(id=rid, value_mgdl=checked.value_mgdl, range_flag=checked.range_flag, original_unit=checked.original_unit,
                         context=checked.context, meal_name=checked.meal_name, source=entry.source, measured_at=entry.measured_at, created_at=r["created_at"], alerts=alerts,
                         meals=entry.meals, exercise=entry.exercise, insulin=entry.insulin, notes=entry.notes)
        return StoredReading(out, patient_id, any(a.severity.value == "critical" for a in alerts))

    def readings(self, patient_id: UUID, start: datetime, end: datetime) -> list[StoredReading]:
        rows = self._all("""select g.*, coalesce(json_agg(json_build_object('type', a.type, 'severity', a.severity,
                                   'message', a.evidence->>'message',
                                   'reviewed', a.status = 'reviewed')) filter (where a.id is not null), '[]') as alerts
                            from glucose_readings g left join alerts a on a.reading_id = g.id
                            where g.patient_id = %s and g.measured_at >= %s and g.measured_at < %s
                            group by g.id order by g.measured_at""", (patient_id, start, end))
        linked = self._linked([r["id"] for r in rows])
        out = []
        for r in rows:
            alerts = [AlertOut(**a) for a in r["alerts"]]
            ro = ReadingOut(id=r["id"], value_mgdl=float(r["value_mgdl"]) if r["value_mgdl"] is not None else None,
                            range_flag=r["range_flag"], original_unit=r["original_unit"], context=r["context"], meal_name=r["meal_name"],
                            source=r["source"], measured_at=r["measured_at"], created_at=r["created_at"], alerts=alerts, **linked[r["id"]])
            out.append(StoredReading(ro, patient_id, any(a.severity.value == "critical" for a in alerts)))
        return out

    def _linked(self, ids: list[UUID]) -> dict[UUID, dict]:
        """Meals, exercise, insulin and notes of these readings (FR-07, FR-08)."""
        out: dict[UUID, dict] = {i: {"meals": [], "exercise": None, "insulin": [], "notes": None} for i in ids}
        if not ids:
            return out
        with self._conn() as c:
            for m in c.execute("select * from meals where reading_id = any(%s) order by eaten_at, created_at", (ids,)):
                out[m["reading_id"]]["meals"].append(MealIn(
                    description=m["description"], portion=m["portion"], food_item_id=m["food_item_id"], eaten_at=m["eaten_at"],
                    carbs_g=float(m["carbs_g"]) if m["carbs_g"] is not None else None, source=m["source"]))
            for x in c.execute("select * from activities where reading_id = any(%s)", (ids,)):
                out[x["reading_id"]]["exercise"] = ExerciseIn(type=x["type"], duration_min=x["duration_min"], intensity=x["intensity"],
                                                              started_at=x["started_at"], source=x["source"])
            for i in c.execute("select * from insulin_doses where reading_id = any(%s) order by taken_at, created_at", (ids,)):
                out[i["reading_id"]]["insulin"].append(InsulinIn(kind=i["kind"], units=float(i["units"]), taken_at=i["taken_at"], source=i["source"]))
            for n in c.execute("select * from notes where reading_id = any(%s)", (ids,)):
                out[n["reading_id"]]["notes"] = NoteIn(text=n["text"], is_medical=n["is_medical"], source=n["source"])
        return out

    def review_alerts(self, patient_id: UUID, reading_id: UUID) -> bool:
        with self._conn() as c, c.transaction():
            if not c.execute("select 1 from glucose_readings where id=%s and patient_id=%s", (reading_id, patient_id)).fetchone():
                return False
            c.execute("update alerts set status='reviewed', updated_at=now() where reading_id=%s and status='open'", (reading_id,))
        return True

    def overview(self, patient_ids: list[UUID], since: datetime) -> dict[UUID, Overview]:
        out = {p: Overview() for p in patient_ids}
        if not patient_ids:
            return out
        with self._conn() as c:
            for r in c.execute("select distinct patient_id from alert_thresholds where patient_id = any(%s)", (patient_ids,)):
                out[r["patient_id"]].has_limits = True
            for r in c.execute("""select g.patient_id, g.created_at, g.measured_at, coalesce(bool_or(a.severity = 'critical'), false) as critical,
                                        count(a.id) filter (where a.status = 'open') as open_alerts
                                 from glucose_readings g left join alerts a on a.reading_id = g.id
                                 where g.patient_id = any(%s) and g.measured_at >= %s group by g.id""", (patient_ids, since)):
                out[r["patient_id"]].entries.append(EntryInfo(r["created_at"], r["measured_at"], r["critical"], r["open_alerts"]))
        return out

    # ---------------- reports
    def saved_report(self, patient_id: UUID, start: date, end: date, language: str) -> Optional[tuple[list, Optional[str]]]:
        r = self._one("""select rows, summary from reports where patient_id=%s and period_from=%s and period_to=%s and language=%s
                         order by generated_at desc limit 1""", (patient_id, start, end, language))
        return (r["rows"], r["summary"]) if r else None

    def save_report(self, patient_id: UUID, start: date, end: date, language: str, rows: list, summary: str) -> None:
        self._exec("insert into reports (patient_id, period_from, period_to, language, rows, summary) values (%s,%s,%s,%s,%s,%s)",
                   (patient_id, start, end, language, json.dumps(rows), summary))

    # ---------------- lifestyle advice
    def add_drafts(self, patient_id: UUID, physician_id: UUID, drafts: list[AdviceDraft]) -> None:
        with self._conn() as c, c.transaction():
            c.execute("update advice set status='superseded' where patient_id=%s and physician_id=%s and status='draft'",
                      (patient_id, physician_id))
            for d in drafts:
                c.execute("insert into advice (patient_id, physician_id, category, draft, evidence, created_at) values (%s,%s,%s,%s,%s,clock_timestamp())",
                          (patient_id, physician_id, d.category, d.draft, json.dumps([e.model_dump(mode="json") for e in d.evidence])))

    def list_advice(self, patient_id: UUID, physician_id: UUID, statuses: tuple[str, ...]) -> list[Advice]:
        return [Advice(**r) for r in self._all(
            "select * from advice where patient_id=%s and physician_id=%s and status = any(%s) order by created_at, id",
            (patient_id, physician_id, list(statuses)))]

    def decide_advice(self, advice_id: UUID, patient_id: UUID, physician_id: UUID, old: str, new: str,
                      message: Optional[str]) -> Optional[Advice]:
        r = self._one("""update advice set status=%s, message=coalesce(%s, message), decided_at=now()
                         where id=%s and patient_id=%s and physician_id=%s and status=%s returning *""",
                      (new, message, advice_id, patient_id, physician_id, old))
        return Advice(**r) if r else None

    # ---------------- ICR / ISF
    def therapy(self, patient_id: UUID) -> list[Therapy]:
        return [Therapy(**r) for r in self._all(
            """select t.version, t.icr, t.isf, d.full_name as physician_name, t.effective_from as approved_at
               from therapy_settings t join physicians d on d.user_id = t.approved_by where t.patient_id=%s order by t.version desc""", (patient_id,))]

    @staticmethod
    def _lock_therapy(c: psycopg.Connection, patient_id: UUID) -> dict:
        """The newest version. Other changes for this patient wait until the transaction ends."""
        c.execute("select 1 from patients where user_id=%s for update", (patient_id,))
        return (c.execute("select version, icr, isf from therapy_settings where patient_id=%s order by version desc limit 1", (patient_id,)).fetchone()
                or {"version": 0, "icr": None, "isf": None})

    @staticmethod
    def _new_therapy(c: psycopg.Connection, patient_id: UUID, physician_id: UUID, version: int, icr, isf, suggestion_id: Optional[UUID] = None) -> None:
        c.execute("insert into therapy_settings (patient_id, icr, isf, version, approved_by, suggestion_id) values (%s,%s,%s,%s,%s,%s)",
                  (patient_id, icr, isf, version, physician_id, suggestion_id))

    def save_therapy(self, patient_id: UUID, physician_id: UUID, t: TherapyIn) -> Optional[Therapy]:
        with self._conn() as c, c.transaction():
            old = self._lock_therapy(c, patient_id)
            if old["version"] != t.version:
                return None
            for name in ("icr", "isf"):
                c.execute("""update suggestions set status='superseded', updated_at=now() where patient_id=%s and parameter=%s
                             and status='pending_approval' and current_value is distinct from %s::numeric""", (patient_id, name, getattr(t, name)))
            self._new_therapy(c, patient_id, physician_id, t.version + 1, t.icr, t.isf)
        return self.therapy(patient_id)[0]

    def pending_suggestions(self, patient_ids: list[UUID]) -> list[Suggestion]:
        self._exec("""update suggestions set status='expired', updated_at=now()
                      where patient_id = any(%s) and status='pending_approval' and created_at < %s""", (patient_ids, utcnow() - SUGGESTION_LIFETIME))
        return [Suggestion(**r) for r in self._all(
            "select * from suggestions where patient_id = any(%s) and status='pending_approval' order by parameter", (patient_ids,))]

    def last_rejections(self, patient_id: UUID) -> dict[str, datetime]:
        return {r["parameter"]: r["at"] for r in self._all(
            "select parameter, max(reviewed_at) as at from suggestions where patient_id=%s and status='rejected' group by parameter", (patient_id,))}

    def add_suggestion(self, patient_id: UUID, draft: SuggestionDraft) -> bool:
        return self._one("""insert into suggestions (patient_id, parameter, current_value, proposed_value, evidence) values (%s,%s,%s,%s,%s)
                            on conflict (patient_id, parameter) where status = 'pending_approval' do nothing returning id""",
                         (patient_id, draft.parameter, draft.current_value, draft.proposed_value, draft.evidence.model_dump_json())) is not None

    def decide_suggestion(self, suggestion_id: UUID, patient_id: UUID, physician_id: UUID, value: Optional[float],
                          note: Optional[str]) -> Optional[Suggestion]:
        with self._conn() as c, c.transaction():
            now = self._lock_therapy(c, patient_id)
            r = c.execute("""update suggestions set status=%s, approved_value=%s, note=%s, reviewed_by=%s, reviewed_at=now(), updated_at=now()
                             where id=%s and patient_id=%s and status='pending_approval' and created_at >= %s returning *""",
                          ("rejected" if value is None else "approved", value, note, physician_id, suggestion_id, patient_id,
                           utcnow() - SUGGESTION_LIFETIME)).fetchone()
            if r is None:
                return None
            if value is not None:
                new = {"icr": now["icr"], "isf": now["isf"], r["parameter"]: value}
                self._new_therapy(c, patient_id, physician_id, now["version"] + 1, new["icr"], new["isf"], suggestion_id)
        return Suggestion(**r)

    def cancel_suggestions(self, patient_id: UUID) -> None:
        self._exec("update suggestions set status='cancelled', updated_at=now() where patient_id=%s and status='pending_approval'", (patient_id,))

    # ---------------- food table
    def add_food(self, name_ar: str, name_en: str, portion: str, carbs_g: float) -> Food:
        """Used by tests and seed scripts."""
        r = self._one("""insert into food_items (name_ar, name_en, standard_portion, carbs_g_per_portion)
                         values (%s,%s,%s,%s) returning id""", (name_ar, name_en, portion, carbs_g))
        return Food(r["id"], name_ar, name_en, portion, carbs_g)

    def list_foods(self) -> list[Food]:
        return [Food(r["id"], r["name_ar"], r["name_en"], r["standard_portion"], float(r["carbs_g_per_portion"]))
                for r in self._all("select * from food_items order by name_en")]

    # ---------------- audit and notifications
    def audit(self, actor_id, action, entity, entity_id, details) -> None:
        self._exec("insert into audit_log (actor_id, action, entity, entity_id, details) values (%s,%s,%s,%s,%s)",
                   (actor_id, action, entity, entity_id, json.dumps(details, default=str)))

    def notify(self, user_id: UUID, type_: str, payload: dict, id_: Optional[UUID] = None, at: Optional[datetime] = None) -> None:
        self._exec("""insert into notifications (id, user_id, type, payload, created_at)
                      values (coalesce(%s, gen_random_uuid()),%s,%s,%s,coalesce(%s, now())) on conflict (id) do nothing""",
                   (id_, user_id, type_, json.dumps(payload, default=str), at))

    def list_notifications(self, user_id: UUID, limit: int) -> list[dict]:
        return self._all("""select id, type, payload, created_at, read_at from notifications
                            where user_id=%s order by created_at desc, id limit %s""", (user_id, limit))

    def read_notifications(self, user_id: UUID, ids: list[UUID]) -> None:
        self._exec("update notifications set read_at=now() where user_id=%s and id = any(%s) and read_at is null", (user_id, ids))

    # helpers for tests
    @property
    def notifications(self) -> list[dict]:
        return self._all("select user_id, type, payload from notifications order by created_at")
