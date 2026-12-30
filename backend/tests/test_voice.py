"""Voice entry (FR-09, UC-03, TC-02, NFR-10)."""
import asyncio
import dataclasses
import json
from datetime import datetime, timedelta

import httpx
import pytest

from app import deps
from app.main import app
from app.services.ai_client import AIUnavailable, GroqGeminiServices

from .conftest import now_iso
from .fakes import FakeAI, voice_answer, wav

URL = "/api/v1/ai/voice"
AR = "قست السكر 180 بعد الغدا، أكلت صحن مقلوبة، ومشيت نص ساعة"


def meal(**kw):
    return {"description": "مقلوبة", "portion": "صحن", "portions": 1, "food_ref": 1, "carbs_g_said": None, "eaten_at": None, **kw}


def send(client, people, audio=None, name="note.wav", who="X"):
    return client.post(URL, files={"audio": (name, wav(2) if audio is None else audio)}, headers=people["h"][who])


def saved(client, people):
    days = [(datetime.now(deps.get_settings().timezone) - timedelta(days=d)).date() for d in (0, 1)]
    return [e for d in days for h in client.get(f"/api/v1/entries/timeline?day={d}", headers=people["h"]["X"]).json()["hours"]
            for e in h["entries"]]


def test_arabic_note_fills_fields_and_saves_nothing(client, people, repo, use_ai):  # FR-09 criteria 1 and 3
    food = repo.add_food("مقلوبة", "Maqluba", "1 plate", 50)  # invented test number, not a real food value
    fake = use_ai(FakeAI(AR, [voice_answer(meals=[meal()], exercise={"type": "مشي", "duration_min": 30, "intensity": None, "started_at": None})]))
    r = send(client, people)
    assert r.status_code == 200, r.text
    b, d = r.json(), r.json()["draft"]
    assert b["transcript"] == AR and b["language"] == "ar" and b["issues"] == []
    assert (d["reading"]["value"], d["reading"]["unit"], d["reading"]["context"]) == (180, "mg/dL", "post_meal")
    assert d["meals"][0]["carbs_g"] == 50 and d["meals"][0]["carbs_basis"] == "table" and d["meals"][0]["food_item_id"] == str(food.id)
    assert d["exercise"]["duration_min"] == 30
    assert saved(client, people) == []
    prompt = fake.extracts[0][1]
    assert "Maqluba" in prompt                                             # FR-AIX-003: food table is in the prompt
    assert "Patient X" not in prompt and str(people["X"].id) not in prompt  # FR-AIX-004: no identity


def test_english_note(client, people, use_ai):  # FR-09 criterion 2
    use_ai(FakeAI("My sugar is 7 millimoles, I took 4 units of rapid insulin", [voice_answer(
        reading={"value": 7.0, "unit": "mmol/L"}, insulin=[{"kind": "rapid", "units": 4, "taken_at": None}])]))
    b = send(client, people).json()
    assert b["language"] == "en" and b["draft"]["reading"]["unit"] == "mmol/L" and b["issues"] == []
    assert b["draft"]["insulin"] == [{"kind": "rapid", "units": 4, "taken_at": None}]


def test_3_am_is_night(client, people, use_ai):  # TC-02
    now = datetime.now(deps.get_settings().timezone)
    at = now.replace(hour=3, minute=0, second=0, microsecond=0)
    at = at if at <= now else at - timedelta(days=1)
    use_ai(FakeAI("قست السكر 65 الساعة 3 الفجر", [voice_answer(reading={"value": 65, "context": None, "measured_at": at.strftime("%Y-%m-%dT%H:%M")})]))
    r = send(client, people).json()["draft"]["reading"]
    assert r["value"] == 65 and r["context"] == "night" and r["time_found"]
    assert datetime.fromisoformat(r["measured_at"]) == at
    assert saved(client, people) == []


def test_half_portion_and_carbs_said_by_patient(client, people, repo, use_ai):  # FR-07
    repo.add_food("مقلوبة", "Maqluba", "1 plate", 50)
    use_ai(FakeAI(AR, [voice_answer(meals=[meal(portions=0.5), meal(carbs_g_said=70), meal(food_ref=99), meal(food_ref=None)])]))
    b = send(client, people).json()
    assert [(m["carbs_g"], m["carbs_basis"]) for m in b["draft"]["meals"]] == [(25, "table"), (70, "patient"), (None, None), (None, None)]
    assert [i["field"] for i in b["issues"]] == ["meals.2.carbs_g", "meals.3.carbs_g"]


def test_values_to_check_are_listed(client, people, use_ai):  # UC-03 steps 5 and 5a
    use_ai(FakeAI(AR, [voice_answer(reading={"value": 650}), voice_answer(reading={"value": 7}), voice_answer(reading={"value": None}),
                       voice_answer(reading={"value": None, "meter_flag": "HI"}),
                       voice_answer(insulin=[{"kind": None, "units": 500, "taken_at": None}])]))
    codes = lambda: [i["code"] for i in send(client, people).json()["issues"]]
    assert codes() == ["confirm_extreme"]
    assert codes() == ["check_unit", "confirm_extreme"]
    assert codes() == ["missing_value"]
    assert codes() == []
    assert codes() == ["out_of_range", "missing_units", "missing_kind"]


def test_bad_answer_is_retried_once(client, people, use_ai):  # FR-AIX-002
    fake = use_ai(FakeAI(AR, ["not json", voice_answer()]))
    assert send(client, people).status_code == 200 and len(fake.extracts) == 2
    fake = use_ai(FakeAI(AR, ["{}", voice_answer(reading={"measured_at": "yesterday"}), voice_answer()]))
    r = send(client, people)
    assert r.status_code == 503 and len(fake.extracts) == 2


def test_failure_keeps_the_captured_text(client, people, use_ai):  # FR-09 criterion 4, NFR-10
    use_ai(FakeAI(AR, extract_error=AIUnavailable("HTTP 429")))
    r = send(client, people)
    assert r.status_code == 503 and r.json()["error"]["code"] == "voice_unavailable" and r.json()["error"]["transcript"] == AR
    use_ai(FakeAI(error=AIUnavailable("down")))
    assert send(client, people).json()["error"]["transcript"] is None


def test_slow_service_times_out(client, people, use_ai):  # NFR-10
    assert deps.get_settings().ai_timeout_s < 15
    fast = dataclasses.replace(deps.get_settings(), ai_timeout_s=0.05)
    app.dependency_overrides[deps.get_settings] = lambda: fast
    try:
        use_ai(FakeAI(AR, [voice_answer()], delay=5))
        r = send(client, people)
    finally:
        app.dependency_overrides.pop(deps.get_settings)
    assert r.status_code == 503 and r.json()["error"]["transcript"] == AR


def test_without_keys_the_patient_is_told_to_type(client, people):  # NFR-10
    use = GroqGeminiServices("", "", "m", "m")
    app.dependency_overrides[deps.get_ai] = lambda: use
    try:
        assert send(client, people).status_code == 503
    finally:
        app.dependency_overrides.pop(deps.get_ai)


def test_audio_limits(client, people, use_ai):  # FR-AIX-001
    fake = use_ai(FakeAI(AR, [voice_answer()]))
    code = lambda r: (r.status_code, r.json()["error"]["code"])
    assert code(send(client, people, wav(62))) == (400, "audio_too_long")
    assert code(send(client, people, b"0" * (5 * 1024 * 1024 + 1))) == (413, "file_too_large")
    assert code(send(client, people, b"not audio")) == (400, "audio_unreadable")
    assert code(send(client, people, name="note.txt")) == (400, "audio_type")
    assert fake.calls == []                                   # nothing was sent to the AI
    assert send(client, people, wav(60)).status_code == 200


def test_no_speech(client, people, use_ai):
    use_ai(FakeAI(""))
    assert send(client, people).json()["error"]["code"] == "no_speech"


def test_patients_only(client, people, use_ai):  # NFR-05
    use_ai(FakeAI())
    assert send(client, people, who="A").status_code == 403
    assert client.post(URL, files={"audio": ("a.wav", wav(1))}).status_code == 401


def test_saving_needs_confirmation(client, people):  # BR-03
    def post(**kw):
        return client.post("/api/v1/entries/readings", json={"value": 120, "measured_at": now_iso(), **kw}, headers=people["h"]["X"])
    m = {"description": "maqluba", "source": "voice"}
    for body in ({"source": "voice"}, {"source": "photo"}, {"meals": [m]}):
        r = post(**body)
        assert r.status_code == 422 and r.json()["error"]["code"] == "confirm_required"
    assert saved(client, people) == []
    assert post(source="voice", confirmed=True).json()["source"] == "voice"
    assert post().status_code == 201  # typed entries work as before


def test_each_part_keeps_its_own_source(client, people, repo):  # FR-10 e
    body = {"value": 120, "source": "photo", "confirmed": True, "measured_at": now_iso(),
            "meals": [{"description": "maqluba", "source": "voice"}], "exercise": {"type": "walk", "duration_min": 10, "source": "voice"},
            "insulin": [{"kind": "rapid", "units": 2, "source": "text"}], "notes": {"text": "tired"}}
    assert client.post("/api/v1/entries/readings", json=body, headers=people["h"]["X"]).status_code == 201
    if hasattr(repo, "dsn"):
        got = [repo._one(f"select source from {t}")["source"] for t in ("glucose_readings", "meals", "activities", "insulin_doses", "notes")]
        assert got == ["photo", "voice", "voice", "text", "photo"]


# ---------- the real client, with a fake network
def test_groq_and_gemini_requests():
    seen = []

    def answer(req: httpx.Request) -> httpx.Response:
        seen.append(req)
        if "groq" in req.url.host:
            return httpx.Response(200, json={"text": " hello "})
        return httpx.Response(200, json={"candidates": [{"content": {"parts": [{"text": "thinking", "thought": True}, {"text": "{}"}]}}]})

    ai = GroqGeminiServices("groq-test", "gemini-test", "whisper-large-v3", "flash-lite", httpx.MockTransport(answer))
    assert asyncio.run(ai.transcribe(b"abc", "m4a")) == "hello"
    assert asyncio.run(ai.extract_json("PROMPT", "text", {"type": "OBJECT"}, b"jpeg")) == "{}"
    groq, gemini = seen
    assert groq.headers["authorization"] == "Bearer groq-test" and b'filename="audio.m4a"' in groq.content
    assert b"whisper-large-v3" in groq.content
    assert "gemini-test" not in str(gemini.url) and gemini.headers["x-goog-api-key"] == "gemini-test"
    body = json.loads(gemini.content)
    assert body["contents"][0]["parts"][0]["inlineData"]["mimeType"] == "image/jpeg"
    assert body["generationConfig"]["responseMimeType"] == "application/json"


@pytest.mark.parametrize("reply", [httpx.Response(429), httpx.Response(500), httpx.Response(200, text="oops"), httpx.ConnectError("no network")])
def test_service_errors(reply):
    def answer(_):
        if isinstance(reply, Exception):
            raise reply
        return reply
    ai = GroqGeminiServices("k", "k", "m", "m", httpx.MockTransport(answer))
    with pytest.raises(AIUnavailable):
        asyncio.run(ai.transcribe(b"abc", "m4a"))


def test_the_named_meal_is_filled_in(client, people, use_ai):
    use_ai(FakeAI(AR, [voice_answer(reading={"meal_name": "lunch"})]))
    assert send(client, people).json()["draft"]["reading"]["meal_name"] == "lunch"
