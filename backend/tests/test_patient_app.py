"""What the patient app needs: plan preview before joining (FR-03) and linked information in the timeline (FR-07, FR-08, FR-11)."""
from datetime import datetime, timedelta

from app.deps import get_settings

from .conftest import link, now_iso


def test_preview_shows_plan_and_uses_nothing(client, people):  # FR-03
    plan = {"patient_name": "Patient X", "delivery": {"mode": "daily", "time": "20:00"},
            "price": {"amount": 150, "currency": "ILS", "period": "per_month"}}
    code = client.post("/api/v1/physician/patients", json=plan, headers=people["h"]["A"]).json()["code"]
    for _ in range(2):  # looking at the plan does not use the code
        r = client.post("/api/v1/links/preview", json={"code": code.lower()}, headers=people["h"]["X"])
        assert r.status_code == 200, r.text
    p = r.json()
    assert p["physician_name"] == "Dr. A" and p["price"]["amount"] == 150 and p["delivery"]["mode"] == "daily"
    assert "patient_name" not in p
    assert client.get("/api/v1/me/care-plan", headers=people["h"]["X"]).json()["care_plan"] is None
    join = {"code": code, "accept_plan_and_price": True, "consent_text_version": "1.0"}
    assert client.post("/api/v1/links/join", json=join, headers=people["h"]["X"]).status_code == 200
    used = client.post("/api/v1/links/preview", json={"code": code}, headers=people["h"]["Y"])
    assert used.status_code == 409 and used.json()["error"]["code"] == "code_invalid"


def test_preview_is_for_patients(client, people):
    assert client.post("/api/v1/links/preview", json={"code": "ABCDEFGH"}, headers=people["h"]["A"]).status_code == 403
    assert client.post("/api/v1/links/preview", json={"code": "ABCDEFGH"}).status_code == 401


def test_timeline_and_physician_see_linked_information(client, people):  # FR-07, FR-08
    link(client, people)
    full = {"value": 180, "context": "post_meal", "measured_at": now_iso(1),
            "meals": [{"description": "مقلوبة", "portion": "1 plate", "carbs_g": 75.5}, {"description": "Salad"}],
            "exercise": {"type": "walking", "duration_min": 30, "intensity": "low"},
            "insulin": [{"kind": "rapid", "units": 4.5}], "notes": {"text": "Felt tired", "is_medical": True}}
    assert client.post("/api/v1/entries/readings", json=full, headers=people["h"]["X"]).status_code == 201
    plain = {"value": 110, "context": "other", "measured_at": now_iso()}
    assert client.post("/api/v1/entries/readings", json=plain, headers=people["h"]["X"]).status_code == 201

    entries = []
    today = datetime.now(get_settings().timezone).date()
    for day in (today - timedelta(days=1), today):  # the test may run just after midnight
        r = client.get(f"/api/v1/entries/timeline?day={day}", headers=people["h"]["X"]).json()
        entries += [e for h in r["hours"] for e in h["entries"]]
    assert [e["value_mgdl"] for e in entries] == [180, 110]
    seen = client.get(f"/api/v1/patients/{people['X'].id}/readings", headers=people["h"]["A"]).json()["readings"]
    for e in (entries[0], seen[1]):
        assert [m["description"] for m in e["meals"]] == ["مقلوبة", "Salad"] and e["meals"][0]["carbs_g"] == 75.5
        assert e["exercise"]["duration_min"] == 30 and e["insulin"][0]["units"] == 4.5
        assert e["notes"] == {"text": "Felt tired", "is_medical": True, "source": e["notes"]["source"]}
    assert entries[1]["meals"] == [] and entries[1]["exercise"] is None and entries[1]["notes"] is None
