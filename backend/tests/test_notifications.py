"""FR-22 and FR-03: the notification centre."""
from datetime import datetime, timedelta, timezone

import pytest

from app.services import delivery
from .conftest import link, now_iso

LIMITS = {"critical_low": 54, "low": 70, "high": 180, "critical_high": 250}


def listed(client, people, who):
    r = client.get("/api/v1/notifications", headers=people["h"][who])
    assert r.status_code == 200, r.text
    return r.json()


def save(client, people, value, **extra):
    r = client.post("/api/v1/entries/readings", json={"value": value, "context": "other", "measured_at": now_iso(1), **extra}, headers=people["h"]["X"])
    assert r.status_code == 201, r.text


def test_right_user_only_and_no_values(client, people):
    link(client, people)
    client.put(f"/api/v1/patients/{people['X'].id}/thresholds", json=LIMITS, headers=people["h"]["A"])
    save(client, people, 48)
    client.put(f"/api/v1/patients/{people['X'].id}/therapy", json={"icr": 10, "isf": 50, "version": 0}, headers=people["h"]["A"])
    doctor, patient = listed(client, people, "A"), listed(client, people, "X")
    assert [n["type"] for n in doctor] == ["critical_alert", "patient_joined"]  # newest first
    assert {(n["patient_id"], n["patient_name"], n["read"]) for n in doctor} == {(str(people["X"].id), "Patient X", False)}
    assert [n["type"] for n in patient] == ["therapy_changed"]
    assert set(doctor[0]) == {"id", "type", "created_at", "read", "patient_id", "patient_name"}  # never a value
    assert listed(client, people, "B") == [] == listed(client, people, "Y")
    assert client.get("/api/v1/notifications").status_code == 401


def test_mark_as_read_changes_only_own(client, people):
    link(client, people)
    n = listed(client, people, "A")[0]
    read = lambda who: client.post("/api/v1/notifications/read", json={"ids": [n["id"]]}, headers=people["h"][who]).status_code
    assert read("B") == read("X") == 204 and not listed(client, people, "A")[0]["read"]
    assert read("A") == 204 and listed(client, people, "A")[0]["read"]
    assert client.post("/api/v1/notifications/read", json={"ids": []}, headers=people["h"]["A"]).status_code == 204


def test_patient_hears_about_plan_changes_and_the_end(client, people):
    plan = link(client, people)
    change = lambda **body: client.patch(f"/api/v1/links/{plan['link_id']}", json=body, headers=people["h"]["A"])
    assert change().status_code == 200 and listed(client, people, "X") == []
    assert change(critical_bypass=False).status_code == change(end_now=True).status_code == 200
    assert [n["type"] for n in listed(client, people, "X")] == ["care_plan_ended", "care_plan_changed"]


@pytest.fixture
def later(monkeypatch):
    """later(hours=…): what the notification centre takes as the time now."""
    from app.routers import notifications
    return lambda **t: monkeypatch.setattr(notifications, "utcnow", lambda: datetime.now(timezone.utc) + timedelta(**t))


def daily(hours_ahead=1):
    """A daily delivery about this many hours from now."""
    return {"mode": "daily", "time": (datetime.now(delivery.CLINIC_TZ) + timedelta(hours=hours_ahead)).strftime("%H:%M")}


def test_scheduled_delivery_is_announced_once(client, people, later):
    link(client, people, delivery=daily())
    client.put(f"/api/v1/patients/{people['X'].id}/thresholds", json=LIMITS, headers=people["h"]["A"])
    delivered = lambda: [n for n in listed(client, people, "A") if n["type"] == "data_delivered"]
    save(client, people, 48)  # critical: announced at once, not again at the delivery
    later(hours=2)
    assert delivered() == []
    save(client, people, 120)
    later(hours=0)
    assert delivered() == []  # still waiting
    later(hours=2)
    first = delivered()
    assert len(first) == 1 and first[0]["patient_name"] == "Patient X" and delivered() == first
    client.post("/api/v1/notifications/read", json={"ids": [first[0]["id"]]}, headers=people["h"]["A"])
    later(hours=50)  # two later deliveries brought nothing
    assert len(delivered()) == 1 and delivered()[0]["read"]


def test_no_delivery_notice_for_realtime_or_after_the_end(client, people, later):
    plan = link(client, people)
    save(client, people, 120)
    later(hours=30)
    assert [n["type"] for n in listed(client, people, "A")] == ["patient_joined"]
    client.patch(f"/api/v1/links/{plan['link_id']}", json={"delivery": daily(), "end_now": True}, headers=people["h"]["A"])
    assert [n["type"] for n in listed(client, people, "A")] == ["patient_joined"]
