"""Cases found in the code review: sending twice, ended plans, old rule versions and prices."""


from .conftest import link, now_iso


def _readings(client, people):
    return client.get(f"/api/v1/patients/{people['X'].id}/readings", headers=people["h"]["A"]).json()["readings"]


def test_the_same_entry_sent_twice_is_saved_once(client, people, repo):  # the first answer was lost
    link(client, people)
    body = {"value": 35, "confirmed_extreme": True, "measured_at": now_iso(5), "meals": [{"description": "Rice", "carbs_g": 60}],
            "exercise": {"type": "walking", "duration_min": 30}, "insulin": [{"kind": "rapid", "units": 4.5}], "notes": {"text": "tired"}}
    send = lambda b: client.post("/api/v1/entries/readings", json=b, headers=people["h"]["X"])  # noqa: E731
    first, again = send(body), send(body)
    assert first.status_code == again.status_code == 201 and first.json()["id"] == again.json()["id"]
    assert again.json()["alerts"][0]["severity"] == "critical" and len(_readings(client, people)) == 1
    # anything different is a new entry
    assert send({**body, "insulin": [{"kind": "rapid", "units": 5}]}).json()["id"] != first.json()["id"]
    assert send({**body, "value": 36}).json()["id"] != first.json()["id"]
    assert len(_readings(client, people)) == 3


def test_code_of_an_ended_plan_does_not_work(client, people):
    plan = client.post("/api/v1/physician/patients", json={"patient_name": "Patient X"}, headers=people["h"]["A"]).json()
    assert client.patch(f"/api/v1/links/{plan['link_id']}", json={"end_now": True}, headers=people["h"]["A"]).status_code == 200
    join = {"code": plan["code"], "accept_plan_and_price": True, "consent_text_version": "1.0"}
    for path, body in (("preview", {"code": plan["code"]}), ("join", join)):
        r = client.post(f"/api/v1/links/{path}", json=body, headers=people["h"]["X"])
        assert r.status_code == 409 and r.json()["error"]["code"] == "code_invalid"
    assert client.get("/api/v1/me/care-plan", headers=people["h"]["X"]).json()["care_plan"] is None


def test_an_old_or_deleted_rule_cannot_come_back(client, people):
    link(client, people)
    url, h = f"/api/v1/patients/{people['X'].id}/instruction-rules", people["h"]["A"]
    old = client.post(url, json={"condition": "above", "value_mgdl": 200, "message": "Call me"}, headers=h).json()["id"]
    new = client.patch(f"{url}/{old}", json={"active": False}, headers=h).json()["id"]
    assert client.patch(f"{url}/{old}", json={"active": True}, headers=h).status_code == 404  # a second tap with the old id
    assert [r["id"] for r in client.get(url, headers=h).json()] == [new]
    assert client.delete(f"{url}/{new}", headers=h).status_code == 204
    assert client.patch(f"{url}/{new}", json={"active": True}, headers=h).status_code == 404
    assert client.get(url, headers=h).json() == []


def test_price_can_be_changed_accepted_and_removed(client, people, repo):  # FR-04
    price = {"amount": 150, "currency": "ILS", "period": "per_month"}
    link_id = link(client, people, price=price)["link_id"]
    change = lambda p: client.patch(f"/api/v1/links/{link_id}", json=p, headers=people["h"]["A"]).json()  # noqa: E731
    accept = lambda p, who="X": client.post("/api/v1/me/care-plan/accept-price", json=p, headers=people["h"][who])  # noqa: E731
    mine = lambda: client.get("/api/v1/me/care-plan", headers=people["h"]["X"]).json()["care_plan"]  # noqa: E731
    assert mine()["price_accepted"] is True
    higher = {**price, "amount": 200}
    assert change({"price": higher})["price_accepted"] is False
    assert accept(price).json()["error"]["code"] == "price_changed" and mine()["price_accepted"] is False  # not the price they saw
    assert accept(higher, "Y").status_code == 409 and accept(higher, "A").status_code == 403
    assert accept(higher).json()["price_accepted"] is True and mine()["price_accepted"] is True
    assert accept(higher).status_code == 200 and sum(n["type"] == "price_accepted" for n in repo.notifications) == 1
    assert change({"critical_bypass": False})["price"]["amount"] == 200  # not mentioned: not changed
    assert change({"price": None})["price"] is None and mine()["price"] is None
