"""Search for a physician, requests, and the physician's answer."""
from datetime import timedelta

import pytest

from app.repo import utcnow

from .conftest import link

PAGE = {"specialty": "endocrinology", "governorate": "bethlehem", "workplace": "Clinic A", "about": "Type 1 diabetes"}
JOIN = {"accept_plan_and_price": True, "consent_text_version": "1.0"}


@pytest.fixture
def api(client, people, repo):
    class Api:
        def call(self, who, method, path, body=None):
            return client.request(method, "/api/v1" + path, json=body, headers=people["h"][who])

        def show(self, who="A", approved=True, **changes):
            r = self.call(who, "PUT", "/physician/listing", PAGE | changes)
            assert r.status_code == 200, r.text
            repo.approve_listing(people[who].id, approved)
            return r.json()

        def ask(self, who="X", doctor="A", **more):
            return self.call(who, "POST", "/me/care-request", {"physician_id": str(people[doctor].id), **more})

        def mine(self, who="X"):
            return self.call(who, "GET", "/me/care-request").json()["request"]

        def waiting(self, who="A"):
            return self.call(who, "GET", "/physician/requests").json()

        def answer(self, what, id_, who="A", **plan):
            return self.call(who, "POST", f"/physician/requests/{id_}/{what}", {"patient_name": "typed", **plan})
    return Api()


def types(repo, user):
    return [n["type"] for n in repo.list_notifications(user.id, 20)]


def test_only_approved_physicians_who_want_it_are_shown(api, people, repo):
    assert api.show(approved=False)["approved"] is False  # saving never approves
    assert api.call("X", "GET", "/doctors").json() == [] and api.ask().status_code == 404
    api.show()
    found, = api.call("X", "GET", "/doctors").json()
    assert (found["name"], found["specialty"], found["governorate"], found["workplace"]) == ("Dr. A", "endocrinology", "bethlehem", "Clinic A")
    assert api.call("A", "PUT", "/physician/listing", PAGE | {"listed": False, "approved": True}).json()["approved"] is True  # kept
    assert api.call("X", "GET", "/doctors").json() == [] and api.ask().status_code == 404
    assert api.call("B", "PUT", "/physician/listing", PAGE | {"approved": True}).json()["approved"] is False


def test_roles(api):
    api.show()
    assert api.call("A", "GET", "/doctors").status_code == 403
    assert api.call("X", "GET", "/physician/requests").status_code == 403
    assert api.call("X", "PUT", "/physician/listing", PAGE).status_code == 403


def test_accept_offers_a_plan_and_nothing_is_shared_before_joining(api, client, people, repo):
    api.show()
    assert api.ask(message="Type 1 for 5 years").status_code == 201
    assert api.mine()["status"] == "waiting" and types(repo, people["A"]) == ["request_new"]
    r, = api.waiting()
    assert (r["patient_name"], r["message"]) == ("Patient X", "Type 1 for 5 years") and api.waiting("B") == []
    assert api.answer("accept", r["id"], who="B").status_code == 409  # not their request
    price = {"amount": 100, "currency": "ILS", "period": "per_month"}
    assert api.answer("accept", r["id"], price=price).status_code == 204
    assert api.waiting() == [] and api.answer("accept", r["id"]).status_code == 409
    mine = api.mine()
    assert mine["status"] == "accepted" and mine["physician_name"] == "Dr. A" and types(repo, people["X"]) == ["request_accepted"]
    assert api.call("A", "GET", f"/patients/{people['X'].id}/readings").status_code == 403  # not joined yet
    row, = api.call("A", "GET", "/physician/patients").json()
    assert (row["patient_name"], row["status"], row["code"]) == ("Patient X", "pending", None)
    assert api.call("X", "POST", "/links/preview", {"code": mine["code"]}).json()["price"]["amount"] == 100
    assert api.call("Y", "POST", "/links/join", {"code": mine["code"], **JOIN}).status_code == 409  # offered to X only
    assert api.call("X", "POST", "/links/join", {"code": mine["code"], **JOIN}).status_code == 200
    assert api.mine() is None and api.call("A", "GET", f"/patients/{people['X'].id}/readings").status_code == 200
    assert api.ask().status_code == 409  # has a physician now


def test_decline_and_ask_again(api, people, repo):
    api.show(), api.show("B")
    api.ask()
    assert api.ask(doctor="B").json()["error"]["code"] == "request_open"  # one at a time
    assert api.answer("decline", api.waiting()[0]["id"]).status_code == 204
    assert api.mine()["status"] == "declined" and types(repo, people["X"]) == ["request_declined"]
    assert api.ask(doctor="B").status_code == 201 and len(api.waiting("B")) == 1


def test_take_back(api):
    api.show()
    api.ask()
    first = api.waiting()[0]["id"]
    assert api.call("X", "DELETE", "/me/care-request").status_code == 204
    assert api.mine() is None and api.waiting() == [] and api.answer("accept", first).status_code == 409
    api.ask()
    api.answer("accept", api.waiting()[0]["id"])
    code = api.mine()["code"]
    api.call("X", "DELETE", "/me/care-request")  # also after it was accepted: the offer ends
    assert api.call("X", "POST", "/links/join", {"code": code, **JOIN}).status_code == 409


def test_an_offer_expires_with_its_code(api, repo):
    api.show()
    api.ask()
    api.answer("accept", api.waiting()[0]["id"])
    code = api.mine()["code"]
    if hasattr(repo, "dsn"):
        repo._exec("update invite_codes set expires_at = now() - interval '1 hour' where code = %s", (code,))
    else:
        repo.codes[code].expires_at = utcnow() - timedelta(hours=1)
    mine = api.mine()
    assert (mine["status"], mine["code"]) == ("expired", None)
    assert api.ask().status_code == 201


def test_joining_another_physician_with_a_code_closes_the_request(api, client, people):
    api.show()
    api.ask()
    link(client, people, physician="B")
    assert api.waiting() == [] and api.mine() is None


def test_the_team_approves_by_email(api, people, repo):
    if not hasattr(repo, "dsn"):
        pytest.skip("the script works on the database")
    from approve_physician import decide, waiting
    email = f"{people['A'].id}@example.test"
    assert decide(repo, email, True) is False  # page not filled in
    api.show(approved=False)
    assert [r["email"] for r in waiting(repo)] == [email]
    assert decide(repo, email, True) and waiting(repo) == [] and len(api.call("X", "GET", "/doctors").json()) == 1
    assert types(repo, people["A"]) == ["listing_approved"]
    decide(repo, email, False)
    assert api.call("X", "GET", "/doctors").json() == []
