"""Physician dashboard: consent for AI abroad, patient list, unusual readings, report and AI summary (FR-15 – FR-18, SRS 8.3)."""
import json
import random
from datetime import datetime, timedelta, timezone
from uuid import uuid4

import httpx
import pytest

from app.deps import get_settings
from app.models import Context, MealIn, RangeFlag, ReadingOut, Source, Unit
from app.services import unusual
from app.services.ai_client import AIUnavailable, GroqGeminiServices
from app.services.report import acceptable, numbers

from .conftest import link, now_iso
from .fakes import FakeAI, wav

LIMITS = {"critical_low": 54, "low": 70, "high": 180, "critical_high": 250}


def limits(client, people, who="A", patient="X"):
    r = client.put(f"/api/v1/patients/{people[patient].id}/thresholds", json=LIMITS, headers=people["h"][who])
    assert r.status_code == 200


def add(client, people, value, minutes_ago=0, who="X", **more):
    body = {"value": value, "context": "other", "measured_at": now_iso(minutes_ago), "confirmed_extreme": True, **more}
    r = client.post("/api/v1/entries/readings", json=body, headers=people["h"][who])
    assert r.status_code == 201, r.text
    return r.json()


def report(client, people, days=2, language="en", who="A"):
    today = datetime.now(get_settings().timezone).date()
    return client.post(f"/api/v1/patients/{people['X'].id}/reports", headers=people["h"][who],
                       json={"from": str(today - timedelta(days=days)), "to": str(today), "language": language})


# ---------------- consent (SRS 8.3)
def test_ai_needs_consent_and_withdrawal_applies_at_once(client, people, use_ai):
    use_ai(FakeAI())
    h = people["h"]["X"]
    send = lambda: client.post("/api/v1/ai/voice", files={"audio": ("a.wav", wav(1))}, headers=h)  # noqa: E731
    assert client.get("/api/v1/me", headers=h).json()["ai_consent"] is True
    assert client.delete("/api/v1/consents/cross_border", headers=h).json() == {"ai_consent": False}
    r = send()
    assert r.status_code == 403 and r.json()["error"]["code"] == "ai_consent_required"
    assert client.post("/api/v1/ai/meter-photo", files={"image": ("a.jpg", b"x")}, headers=h).status_code == 403
    assert client.post("/api/v1/consents", json={"type": "cross_border", "text_version": "1.0"}, headers=h).status_code == 201
    assert client.get("/api/v1/me", headers=h).json()["ai_consent"] is True


def test_physician_profile_needs_specialty_and_workplace(client, repo):  # FR-AUTH-004
    from .conftest import token_for
    uid = uuid4()
    if hasattr(repo, "dsn"):
        import psycopg
        with psycopg.connect(repo.dsn, autocommit=True) as c:
            c.execute("insert into auth.users (id, email) values (%s, 'doc@test')", (uid,))
    h = {"Authorization": f"Bearer {token_for(uid)}"}
    body = {"role": "physician", "full_name": "Dr. New", "accept_processing": True, "consent_text_version": "1.0"}
    assert client.post("/api/v1/me/profile", json=body, headers=h).status_code == 400
    assert client.post("/api/v1/me/profile", json={**body, "specialty": "Endocrinology", "workplace": "Clinic"}, headers=h).status_code == 201


# ---------------- patient list (FR-16)
def test_critical_patients_first_until_reviewed(client, people):
    link(client, people, "A", "Y"), link(client, people, "A", "X")
    row = lambda: client.get("/api/v1/physician/patients", headers=people["h"]["A"]).json()  # noqa: E731
    assert [r["attention"] for r in row()] == ["limits_not_set", "limits_not_set"]
    limits(client, people), limits(client, people, patient="Y")
    add(client, people, 200, who="Y")
    low = add(client, people, 50)
    assert [(r["patient_name"], r["attention"], r["open_alerts"]) for r in row()] == [("Patient X", "critical", 1), ("Patient Y", "needs_review", 1)]
    url = f"/api/v1/patients/{people['X'].id}/readings/{low['id']}/review"
    assert client.post(url, headers=people["h"]["B"]).status_code == 403
    assert client.post(url, headers=people["h"]["A"]).status_code == 204
    assert [(r["patient_name"], r["attention"]) for r in row()] == [("Patient Y", "needs_review"), ("Patient X", "stable")]
    # a reading of another patient cannot be reviewed through this patient
    other = add(client, people, 210, who="Y")
    assert client.post(f"/api/v1/patients/{people['X'].id}/readings/{other['id']}/review", headers=people["h"]["A"]).status_code == 404


def test_list_and_report_hide_undelivered_entries(client, people, use_ai):  # FR-03
    use_ai(FakeAI(error=AIUnavailable("off")))
    hour_ago = (datetime.now(get_settings().timezone) - timedelta(hours=1)).strftime("%H:%M")
    link(client, people, delivery={"mode": "daily", "time": hour_ago})
    limits(client, people)
    add(client, people, 200)
    row = client.get("/api/v1/physician/patients", headers=people["h"]["A"]).json()[0]
    assert row["open_alerts"] == 0 and row["last_entry_at"] is None and row["attention"] == "stable"
    assert report(client, people).json()["rows"] == []
    add(client, people, 45)  # critical: delivered at once
    assert [r["value_mgdl"] for r in report(client, people).json()["rows"]] == [45]


# ---------------- report (FR-17)
def test_report_rows_windows_and_reasons(client, people, use_ai):
    use_ai(FakeAI(error=AIUnavailable("off")))
    link(client, people), limits(client, people)
    ago = lambda h: now_iso(int(h * 60))  # noqa: E731
    add(client, people, 110, 11 * 60, exercise={"type": "running", "duration_min": 40}, notes={"text": "I have fever"})
    add(client, people, 120, 9 * 60, meals=[{"description": "Rice", "carbs_g": 60, "eaten_at": ago(9)}])
    low = add(client, people, 60, 60)
    high = add(client, people, 260, 0, meals=[{"description": "Kunafa", "carbs_g": 70, "eaten_at": ago(1)}],
               insulin=[{"kind": "basal", "units": 10}], source="voice", confirmed=True)
    b = report(client, people).json()
    assert b["stats"] == {"readings": 4, "abnormal": 2, "low": 1, "high": 1}
    assert b["summary"] is None and b["summary_status"] == "unavailable"  # TC-07: the report opens anyway
    h, l = b["rows"]
    assert (h["reading_id"], h["direction"], h["severity"], h["source"]) == (high["id"], "high", "critical", "voice")
    assert (l["reading_id"], l["direction"], l["severity"]) == (low["id"], "low", "warning")
    assert [(e["kind"], e["text"], e["amount"]) for e in l["events"]] == [("exercise", "running", 40), ("note", "I have fever", None)]
    assert l["reasons"] == ["exercise", "illness_or_stress"]  # the meal was 8 h before: outside its 4 h
    assert "Kunafa" in [e["text"] for e in h["events"]] and "Rice" not in [e["text"] for e in h["events"]]
    assert h["reasons"] == ["meal_without_rapid", "illness_or_stress"]


def test_report_only_for_own_physician_and_valid_period(client, people):
    link(client, people)
    assert report(client, people, who="B").status_code == 403
    assert report(client, people, who="X").status_code == 403
    assert report(client, people, days=95).status_code == 400
    assert report(client, people).json()["summary_status"] == "nothing_to_report"


# ---------------- AI summary (FR-18)
def test_summary_is_checked_cached_and_sends_no_identity(client, people, use_ai):
    link(client, people), limits(client, people)
    add(client, people, 260, 1, notes={"text": "Patient X, call my mother Huda"})
    fake = use_ai(FakeAI(answers=[{"summary": "One reading of 260 mg/dL; the average was 199."}, {"summary": "There was 1 high reading: 260 mg/dL."}]))
    b = report(client, people).json()
    assert b["summary"] == "There was 1 high reading: 260 mg/dL." and b["summary_status"] == "ready"  # 199 is invented → second try
    _, prompt, data = fake.calls[0]
    assert "English" in prompt
    for private in ("Patient X", "Huda", str(people["X"].id), b["rows"][0]["reading_id"]):
        assert private not in prompt + data
    assert report(client, people).json()["summary"] == b["summary"] and len(fake.calls) == 2  # FR-REP-001: from the cache
    add(client, people, 270)
    fake.answers = [{"summary": "270 mg/dL and 260 mg/dL were high."}]
    assert report(client, people).json()["summary"].startswith("270") and len(fake.calls) == 3


@pytest.mark.parametrize("answer", ["not json", {"summary": "Reading 999."}, {"summary": "word " * 201}, {"summary": ""}])
def test_bad_summaries_are_never_shown(client, people, use_ai, answer):
    link(client, people), limits(client, people)
    add(client, people, 260)
    use_ai(FakeAI(answers=[answer, answer]))
    b = report(client, people).json()
    assert b["summary"] is None and b["summary_status"] == "unavailable" and len(b["rows"]) == 1


def test_no_summary_without_the_patients_consent(client, people, use_ai):
    link(client, people), limits(client, people)
    add(client, people, 260)
    fake = use_ai(FakeAI(answers=[{"summary": "260 mg/dL."}]))
    client.delete("/api/v1/consents/cross_border", headers=people["h"]["X"])
    b = report(client, people).json()
    assert b["summary_status"] == "no_consent" and b["summary"] is None and fake.calls == [] and len(b["rows"]) == 1


def test_numbers_in_arabic_digits_are_checked_too():
    assert numbers("القراءة ٢٦٠ ثم ٧٫٥") == {260, 7.5}
    assert acceptable("القراءة ٢٦٠", '{"v": 260.0}') and not acceptable("القراءة ٢٦١", '{"v": 260.0}')


def test_summary_uses_its_own_model():
    import asyncio
    seen = []

    def answer(request):
        seen.append(str(request.url))
        return httpx.Response(200, json={"candidates": [{"content": {"parts": [{"text": "{}"}]}}]})
    ai = GroqGeminiServices("g", "k", "stt", "lite", summary_model="flash", transport=httpx.MockTransport(answer))
    asyncio.run(ai.summarize("p", "t", {}))
    asyncio.run(ai.extract_json("p", "t", {}))
    assert "/models/flash:" in seen[0] and "/models/lite:" in seen[1]


# ---------------- unusual readings (FR-15)
def _history(days=30, per_day=4):
    rng, now = random.Random(1), datetime.now(timezone.utc).replace(hour=0, minute=0, second=0, microsecond=0)
    out = []
    for d in range(days):
        for hour, ctx, base in [(4, "fasting", 110), (10, "pre_meal", 120), (12, "post_meal", 160), (19, "bedtime", 130)][:per_day]:
            at = now - timedelta(days=d + 1) + timedelta(hours=hour, minutes=rng.randint(0, 40))
            meals = [MealIn(description="m", carbs_g=rng.randint(50, 70))] if ctx == "post_meal" else []
            out.append(ReadingOut(id=uuid4(), value_mgdl=base + rng.randint(-15, 15), range_flag=RangeFlag.none, original_unit=Unit.mgdl,
                                  context=Context(ctx), source=Source.text, measured_at=at, created_at=at, meals=meals))
    return out


def test_unusual_finds_the_odd_reading_and_not_many_others():
    tz, data = get_settings().timezone, _history()
    odd = data[40].model_copy(update={"id": uuid4(), "value_mgdl": 330, "context": Context.night,
                                      "measured_at": data[40].measured_at.replace(hour=1), "meals": []})
    found = unusual.find(data + [odd], tz)
    assert odd.id in found and len(found) <= 4
    assert len(unusual.find(data, tz)) <= 3


def test_unusual_needs_30_readings_over_2_weeks(client, people):
    tz = get_settings().timezone
    assert unusual.find(_history(days=7, per_day=4), tz) is None  # 28 readings
    assert unusual.find(_history(days=10, per_day=4), tz) is None  # 40 readings, 10 days
    link(client, people)
    r = client.get(f"/api/v1/patients/{people['X'].id}/unusual", headers=people["h"]["A"])
    assert r.json() == {"status": "not_enough_data", "reading_ids": []}
    assert client.get(f"/api/v1/patients/{people['X'].id}/unusual", headers=people["h"]["B"]).status_code == 403


def test_the_meal_of_a_check_is_kept_and_shown_in_the_report(client, people):
    link(client, people)
    limits(client, people)
    named = add(client, people, 290, 10, context="post_meal", meal_name="breakfast")
    assert named["meal_name"] == "breakfast"
    assert add(client, people, 290, 20, context="post_meal")["meal_name"] is None  # another meal, or an older app
    assert add(client, people, 290, 30, context="bedtime", meal_name="dinner")["meal_name"] is None  # not about a meal
    rows = report(client, people).json()["rows"]
    assert [(r["context"], r["meal_name"]) for r in rows] == [("post_meal", "breakfast"), ("post_meal", None), ("bedtime", None)]
    bad = client.post("/api/v1/entries/readings", headers=people["h"]["X"],
                      json={"value": 120, "context": "pre_meal", "meal_name": "party", "measured_at": now_iso()})
    assert bad.status_code == 400
