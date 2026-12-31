"""Lifestyle advice: the AI drafts, the physician decides, the patient sees only approved words. Never insulin (BR-04)."""
import json

import pytest

from app.services.advice import acceptable
from app.services.ai_client import AIUnavailable

from .conftest import link
from .fakes import FakeAI
from .test_dashboard import add, limits

SNACK = "Have a snack before you exercise, and check your glucose afterwards."


def item(text=SNACK, readings=(1, 2), category="exercise"):
    return {"category": category, "text": text, "readings": list(readings)}


@pytest.fixture
def api(client, people):
    x = people["X"].id

    class Api:
        def setup(self, lows=2):
            link(client, people), limits(client, people)
            for i in range(lows):
                add(client, people, 60 - i, 360 + i * 1440, exercise={"type": "Football", "duration_min": 60},
                    insulin=[{"kind": "rapid", "units": 7}], notes={"text": "call my mother Huda"})

        def draft(self, who="A", language="en"):
            return client.post(f"/api/v1/patients/{x}/advice/drafts", json={"language": language}, headers=people["h"][who])

        def all(self, who="A"):
            return client.get(f"/api/v1/patients/{x}/advice", headers=people["h"][who])

        def decide(self, id_, decision, message=None, who="A"):
            return client.post(f"/api/v1/patients/{x}/advice/{id_}/decision", json={"decision": decision, "message": message}, headers=people["h"][who])

        def mine(self, who="X"):
            return client.get("/api/v1/me/advice", headers=people["h"][who]).json()
    return Api()


def test_patient_sees_only_the_words_the_physician_approved(api, repo, use_ai, people):
    api.setup()
    use_ai(FakeAI(answers=[{"advice": [item(), item("Eat dinner at a regular time.", category="routine")]}]))
    assert api.draft().json() == {"status": "ready"}
    first, second = api.all().json()
    assert first["draft"] == SNACK and first["status"] == "draft" and [e["value_mgdl"] for e in first["evidence"]] == [60, 59]
    assert api.mine() == []
    ok = api.decide(first["id"], "approve", "  Eat half a banana before football.  ").json()
    assert (ok["status"], ok["message"], ok["draft"]) == ("approved", "Eat half a banana before football.", SNACK)
    assert api.decide(second["id"], "reject").json()["status"] == "rejected"
    mine = api.mine()
    assert [(m["message"], m["physician_name"]) for m in mine] == [("Eat half a banana before football.", "Dr. A")]
    assert "draft" not in mine[0] and "evidence" not in mine[0] and api.mine("Y") == []
    assert any(n["type"] == "advice_approved" and n["user_id"] == people["X"].id for n in repo.notifications)
    assert api.decide(first["id"], "approve", "again").status_code == 409
    assert api.decide(second["id"], "approve", "again").status_code == 409
    assert api.decide(first["id"], "withdraw").json()["status"] == "withdrawn"
    assert api.mine() == [] and api.all().json() == []


def test_new_drafts_replace_waiting_ones_but_not_approved_advice(api, use_ai):
    api.setup()
    use_ai(FakeAI(answers=[{"advice": [item()]}, {"advice": [item("Take a walk after lunch.")]}, {"advice": [item("Sleep at a regular time.")]}]))
    api.draft()
    a = api.all().json()[0]
    api.decide(a["id"], "approve", a["draft"])
    api.draft()
    waiting = api.all().json()[1]
    api.draft()
    assert [(x["draft"], x["status"]) for x in api.all().json()] == [(SNACK, "approved"), ("Sleep at a regular time.", "draft")]
    assert api.decide(waiting["id"], "approve", "x").status_code == 409


def test_only_the_supervising_physician(api, client, use_ai, people):
    api.setup()
    use_ai(FakeAI(answers=[{"advice": [item()]}]))
    api.draft()
    id_ = api.all().json()[0]["id"]
    for who in ("B", "X"):
        assert api.draft(who).status_code == api.all(who).status_code == api.decide(id_, "approve", "x", who).status_code == 403
    assert api.decide(id_, "approve").status_code == 400  # the words must be sent
    api.decide(id_, "approve", "ok then")
    link_id = client.get("/api/v1/physician/patients", headers=people["h"]["A"]).json()[0]["link_id"]
    client.patch(f"/api/v1/links/{link_id}", json={"end_now": True}, headers=people["h"]["A"])
    assert api.mine() == []  # advice ends with the care plan


def test_request_has_no_identity_no_notes_and_no_insulin(api, use_ai, people):
    api.setup()
    fake = use_ai(FakeAI(answers=[{"advice": []}]))
    assert api.draft().json() == {"status": "no_pattern"}
    _, prompt, data = fake.calls[0]
    for private in ("Patient X", "Huda", str(people["X"].id), "rapid", "insulin"):
        assert private not in data
    assert "Football" in data and [r["no"] for r in json.loads(data)["abnormal_readings"]] == [1, 2] and "in English" in prompt


@pytest.mark.parametrize("bad", [
    item("Take more insulin before football."), item("Eat 15 grams of sugar."), item("كل ١٥ غرام سكر قبل الرياضة."),
    item(readings=[1]), item(readings=[1, 1]), item(readings=[1, 9]), item(readings=[0, 1]), item("x" * 301), item(""), item(category="dose")])
def test_drafts_that_break_a_rule_are_never_stored(api, use_ai, bad):
    api.setup()
    fake = use_ai(FakeAI(answers=[{"advice": [bad]}, {"advice": [bad]}]))
    assert api.draft().json() == {"status": "unavailable"} and len(fake.calls) == 2 and api.all().json() == []


def test_a_bad_draft_does_not_take_the_good_one_with_it(api, use_ai):
    api.setup()
    use_ai(FakeAI(answers=[{"advice": [item("Lower your dose."), item()]}]))
    assert api.draft().json() == {"status": "ready"} and [a["draft"] for a in api.all().json()] == [SNACK]


def test_no_request_without_consent_or_without_a_pattern(api, client, people, use_ai):
    api.setup(lows=1)
    fake = use_ai(FakeAI(answers=[]))
    assert api.draft().json() == {"status": "no_pattern"}
    # high after a meal with no insulin recorded, and illness: food advice would miss the point
    add(client, people, 260, 5, meals=[{"description": "Rice", "carbs_g": 60}])
    add(client, people, 270, 3, notes={"text": "fever"})
    assert api.draft().json() == {"status": "no_pattern"}
    client.delete("/api/v1/consents/cross_border", headers=people["h"]["X"])
    assert api.draft().json() == {"status": "no_consent"} and fake.calls == []


def test_a_low_and_a_high_reading_are_not_a_pattern(api, client, people, use_ai):
    api.setup()
    add(client, people, 260, 5)
    bad = item(readings=[1, 2])  # 1 is the high one
    use_ai(FakeAI(answers=[{"advice": [bad]}, {"advice": [item(readings=[2, 3])]}]))
    assert api.draft().json() == {"status": "ready"}
    assert [e["direction"] for e in api.all().json()[0]["evidence"]] == ["low", "low"]


def test_ai_down(api, use_ai):
    api.setup()
    use_ai(FakeAI(error=AIUnavailable("off")))
    assert api.draft().json() == {"status": "unavailable"}


@pytest.mark.parametrize("text", [
    "زد جرعة الإنسولين قبل الأكل", "خذ وحدتين قبل الرياضة", "زد الإِنْسُولِين قبل الأكل", "زد الأنـسـولين قبل الأكل", "استعمل الإبرة قبل الأكل",
    "خذ الدواء بعد الأكل", "Take an extra shot before lunch", "Ask for a correction bolus", "Use your pen before you eat", "Take ins\u200bulin before lunch"])
def test_words_about_insulin_or_medicine_are_caught(text):
    assert not acceptable(text)


@pytest.mark.parametrize("text", [
    SNACK, "تناول وجبة خفيفة قبل الرياضة، وافحص السكر بعدها.", "Open the window and take a walk after dinner.", "جرّب حصة أصغر من الأرز على الغداء، وأضف السلطة."])
def test_plain_lifestyle_advice_passes(text):
    assert acceptable(text)
