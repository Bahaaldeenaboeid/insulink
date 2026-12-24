"""API tests (SRS Section 7: TC-01, TC-03, TC-04, TC-08, TC-09, TC-11; NFR-05)."""
from datetime import date, timedelta

from .conftest import link, now_iso


def test_health(client):
    assert client.get("/health").json()["status"] == "ok"


def test_no_token_401(client, people):  # NFR-05
    r = client.post("/api/v1/entries/readings", json={"value": 100, "measured_at": now_iso()})
    assert r.status_code == 401 and r.json()["error"]["code"] == "no_token"
    r = client.get("/api/v1/physician/patients", headers={"Authorization": "Bearer not-a-token"})
    assert r.status_code == 401


def test_roles_enforced(client, people):
    r = client.post("/api/v1/physician/patients", json={"patient_name": "X"}, headers=people["h"]["X"])
    assert r.status_code == 403


def test_care_plan_join_and_code_once(client, people):  # FR-02, FR-03, TC-08
    plan = {"patient_name": "Patient X", "delivery": {"mode": "daily", "time": "20:00"},
            "price": {"amount": 150, "currency": "ILS", "period": "per_month"}}
    r = client.post("/api/v1/physician/patients", json=plan, headers=people["h"]["A"])
    code = r.json()["code"]
    assert len(code) == 8 and r.json()["status"] == "pending"
    body = {"code": code, "accept_plan_and_price": True, "consent_text_version": "1.0"}
    assert client.post("/api/v1/links/join", json={**body, "accept_plan_and_price": False}, headers=people["h"]["X"]).status_code == 422
    j = client.post("/api/v1/links/join", json=body, headers=people["h"]["X"])
    assert j.status_code == 200 and j.json()["status"] == "active" and j.json()["price_accepted"]
    again = client.post("/api/v1/links/join", json=body, headers=people["h"]["Y"])
    assert again.status_code == 409 and again.json()["error"]["code"] == "code_invalid"


def test_other_physician_blocked(client, people):  # TC-01
    link(client, people, "B", "Y")
    r = client.get(f"/api/v1/patients/{people['Y'].id}/readings", headers=people["h"]["A"])
    assert r.status_code == 403
    r = client.put(f"/api/v1/patients/{people['Y'].id}/thresholds",
                   json={"critical_low": 54, "low": 70, "high": 180, "critical_high": 250}, headers=people["h"]["A"])
    assert r.status_code == 403


def test_extreme_value_flow(client, people, repo):  # FR-10, TC-03
    link(client, people)
    r = client.post("/api/v1/entries/readings", json={"value": 650, "measured_at": now_iso()}, headers=people["h"]["X"])
    assert r.status_code == 422 and r.json()["error"]["code"] == "confirm_extreme"
    r = client.post("/api/v1/entries/readings", json={"value": 650, "confirmed_extreme": True, "measured_at": now_iso()},
                    headers=people["h"]["X"])
    assert r.status_code == 201 and r.json()["alerts"][0]["severity"] == "critical"
    assert any(n["type"] == "critical_alert" and n["user_id"] == people["A"].id for n in repo.notifications)
    r = client.post("/api/v1/entries/readings", json={"value": 2000, "confirmed_extreme": True, "measured_at": now_iso()},
                    headers=people["h"]["X"])
    assert r.json()["error"]["code"] == "typing_error"


def test_instruction_rule_popup(client, people):  # FR-13, TC-11
    link(client, people)
    pid = people["X"].id
    msg = "Take 2–3 units of rapid insulin and check again in 2 hours"
    r = client.post(f"/api/v1/patients/{pid}/instruction-rules",
                    json={"condition": "above", "value_mgdl": 250, "message": msg}, headers=people["h"]["A"])
    assert r.status_code == 201
    high = client.post("/api/v1/entries/readings", json={"value": 260, "context": "other", "measured_at": now_iso()},
                       headers=people["h"]["X"]).json()
    assert high["instructions"][0]["message"] == msg and high["instructions"][0]["physician_name"] == "Dr. A"
    ok = client.post("/api/v1/entries/readings", json={"value": 240, "context": "other", "measured_at": now_iso()},
                     headers=people["h"]["X"]).json()
    assert ok["instructions"] == []
    # editing creates a new version; switching off stops the pop-up
    rid = r.json()["id"]
    e = client.patch(f"/api/v1/patients/{pid}/instruction-rules/{rid}", json={"active": False}, headers=people["h"]["A"])
    assert e.status_code == 200 and e.json()["version"] == 2
    again = client.post("/api/v1/entries/readings", json={"value": 260, "context": "other", "measured_at": now_iso()},
                        headers=people["h"]["X"]).json()
    assert again["instructions"] == []


def test_limits_and_delivery(client, people):  # FR-12, FR-03 (TC-04, TC-09)
    link(client, people, delivery={"mode": "weekly", "time": "09:00", "weekdays": [6]})
    pid = people["X"].id
    t = client.put(f"/api/v1/patients/{pid}/thresholds", json={"critical_low": 54, "low": 70, "high": 180, "critical_high": 250},
                   headers=people["h"]["A"])
    assert t.status_code == 200 and t.json()["version"] == 1
    low = client.post("/api/v1/entries/readings", json={"value": 50, "context": "night", "measured_at": now_iso()},
                      headers=people["h"]["X"]).json()
    assert low["alerts"][0]["severity"] == "critical"
    client.post("/api/v1/entries/readings", json={"value": 120, "context": "fasting", "measured_at": now_iso()}, headers=people["h"]["X"])
    seen = client.get(f"/api/v1/patients/{pid}/readings", headers=people["h"]["A"]).json()
    # the critical reading is delivered now; the routine one waits for the weekly delivery
    assert [r["value_mgdl"] for r in seen["readings"]] == [50]
    assert seen["waiting_for_next_delivery"] == 1 and seen["next_delivery"]


def test_end_care_plan(client, people):  # FR-04
    plan = link(client, people)
    r = client.patch(f"/api/v1/links/{plan['link_id']}", json={"end_now": True}, headers=people["h"]["A"])
    assert r.json()["status"] == "ended"
    assert client.get(f"/api/v1/patients/{people['X'].id}/readings", headers=people["h"]["A"]).status_code == 403
    past = (date.today() - timedelta(days=1)).isoformat()
    other = link(client, people, "B", "Y")
    assert client.patch(f"/api/v1/links/{other['link_id']}", json={"care_end": past}, headers=people["h"]["B"]).status_code == 422


def test_timeline(client, people):  # FR-11
    client.post("/api/v1/entries/readings", json={"value": 110, "context": "fasting", "measured_at": now_iso(5)}, headers=people["h"]["X"])
    today = date.today().isoformat()
    r = client.get(f"/api/v1/entries/timeline?day={today}", headers=people["h"]["X"]).json()
    assert len(r["hours"]) == 24


def test_profile_after_sign_up(client, repo):  # FR-01, FR-24
    from uuid import uuid4
    from .conftest import token_for
    uid = uuid4()
    if hasattr(repo, "dsn"):  # Supabase creates auth.users at sign-up; simulate it on the test database
        import psycopg
        with psycopg.connect(repo.dsn, autocommit=True) as c:
            c.execute("insert into auth.users (id, email) values (%s, %s)", (uid, "new@test"))
    h = {"Authorization": f"Bearer {token_for(uid)}"}
    assert client.get("/api/v1/me", headers=h).status_code == 403
    body = {"role": "patient", "full_name": "New Patient", "accept_processing": False, "consent_text_version": "1.0"}
    assert client.post("/api/v1/me/profile", json=body, headers=h).status_code == 422
    assert client.post("/api/v1/me/profile", json={**body, "accept_processing": True}, headers=h).status_code == 201
    assert client.get("/api/v1/me", headers=h).json()["role"] == "patient"
    assert client.post("/api/v1/me/profile", json={**body, "accept_processing": True}, headers=h).status_code == 409
