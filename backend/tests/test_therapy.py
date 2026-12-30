"""ICR / ISF: signed rules suggest, the physician decides, the patient sees approved values only (FR-19 – FR-21, NFR-08).

The numbers in RULES are invented for these tests. They are not medical advice.
"""
import json
from datetime import datetime, timedelta, timezone

import pytest

from app.deps import get_rules
from app.main import app
from app.services.therapy import RULES_FILE, Rules, load_rules

from .conftest import link, now_iso
from .test_dashboard import add, limits

ONE = {"min_value": 5, "max_value": 100, "days": 14, "min_cases": 3, "check_from_hours": 2, "check_to_hours": 4, "margin_percent": 20,
       "share_percent": 60, "max_lows": 0, "step_percent": 10}
RULES = {"approved_by": "TEST ONLY", "approved_on": "2026-01-01", "icr": ONE, "isf": ONE}


@pytest.fixture
def api(client, people, repo):
    x, h = people["X"].id, people["h"]

    class Api:
        def rules(self, **icr_and_isf):
            r = Rules.model_validate({**RULES, "icr": ONE | icr_and_isf, "isf": ONE | icr_and_isf})
            app.dependency_overrides[get_rules] = lambda: r

        def setup(self, icr=10, isf=50):
            link(client, people), limits(client, people), self.rules()
            assert self.put(icr=icr, isf=isf, version=0).status_code == 200
            self.backdate()

        def backdate(self, days=29):
            """Suggestions use only readings taken since the current value was set."""
            if hasattr(repo, "dsn"):
                repo._exec("update therapy_settings set effective_from = now() - make_interval(days => %s)", (days,))
            else:
                for t in repo.therapies[x]:
                    t.approved_at = datetime.now(timezone.utc) - timedelta(days=days)

        def put(self, who="A", **body):
            return client.put(f"/api/v1/patients/{x}/therapy", json=body, headers=h[who])

        def get(self, who="A"):
            return client.get(f"/api/v1/patients/{x}/therapy", headers=h[who])

        def check(self, who="A"):
            return client.post(f"/api/v1/patients/{x}/suggestions/check", headers=h[who])

        def pending(self):
            return self.get().json()["suggestions"]

        def decide(self, id_, who="A", **body):
            return client.post(f"/api/v1/patients/{x}/suggestions/{id_}/decision", json=body, headers=h[who])

        def mine(self, who="X"):
            return client.get("/api/v1/me/therapy-settings", headers=h[who]).json()

        def meal(self, day, value, units=6, **more):
            at = day * 1440 + 30
            eaten = {"eaten_at": now_iso(at + 150)}
            add(client, people, value, at, context="post_meal", meals=[{"description": "Rice", "carbs_g": 60, **eaten}],
                insulin=[{"kind": "rapid", "units": units, "taken_at": now_iso(at + 150)}], **more)

        def correction(self, day, before, after, units=2):
            at = day * 1440 + 30
            add(client, people, before, at + 150, insulin=[{"kind": "rapid", "units": units}])
            add(client, people, after, at)
    yield Api()
    app.dependency_overrides.pop(get_rules, None)


# ---------------- the rules file
def test_suggestions_are_off_until_physicians_sign_the_rules(api, client, people):
    assert load_rules() is None  # the file in this project
    link(client, people), limits(client, people)
    assert api.put(icr=10, isf=50, version=0).status_code == 200
    for day in range(5):
        api.meal(day, 240)
    assert api.check().json() == {"status": "rules_not_set"} and api.pending() == [] and api.get().json()["ranges"] is None


@pytest.mark.parametrize("change", [{"min_value": None}, {"min_value": 200}, {"share_percent": 40}, {"typo": 1}, {"step_percent": 0}])
def test_an_incomplete_or_wrong_rules_file_switches_suggestions_off(tmp_path, change):
    f = tmp_path / "rules.json"
    f.write_text(json.dumps(RULES), encoding="utf-8")
    assert load_rules(f) is not None
    f.write_text(json.dumps({**RULES, "isf": ONE | change}), encoding="utf-8")
    assert load_rules(f) is None
    f.write_text("{", encoding="utf-8")
    assert load_rules(f) is None and load_rules(tmp_path / "none.json") is None


def test_rules_file_has_every_field():
    raw = json.loads(RULES_FILE.read_text(encoding="utf-8"))
    assert set(raw["icr"]) == set(raw["isf"]) == set(ONE)


# ---------------- values set by the physician (BR-01, FR-21)
def test_physician_sets_values_and_patient_sees_the_history(api, client, people, repo):
    link(client, people)
    assert api.mine() == {"current": None, "history": []}
    assert api.put(version=0).status_code == 400 and api.put(icr=0, version=0).status_code == 400
    assert api.put(icr=10, version=0).json()["version"] == 1
    assert api.put(icr=10, isf=50, version=0).status_code == 409  # someone saved meanwhile
    assert api.put(icr=10, isf=50, version=1).json()["version"] == 2
    assert api.put(icr=10, isf=50, version=2).json()["version"] == 2  # nothing changed
    m = api.mine()
    assert (m["current"]["icr"], m["current"]["isf"], m["current"]["approved_by"]) == (10, 50, "Dr. A")
    assert [(t["icr"], t["isf"]) for t in m["history"]] == [(10, None)] and api.mine("Y")["current"] is None
    assert sum(n["type"] == "therapy_changed" and n["user_id"] == people["X"].id for n in repo.notifications) == 2


def test_only_the_supervising_physician(api):
    api.setup()
    for i in range(3):
        api.meal(i, 240)
    api.check()
    id_ = api.pending()[0]["id"]
    for who in ("B", "X"):
        assert {api.put(who, icr=9, version=1).status_code, api.get(who).status_code, api.check(who).status_code,
                api.decide(id_, who, action="approve", value=9).status_code} == {403}
    assert api.mine()["current"]["icr"] == 10


# ---------------- suggestions (FR-19)
def test_highs_after_meals_suggest_a_lower_icr_and_the_patient_sees_nothing(api, client, people, repo):
    api.setup()
    for i, v in enumerate((240, 250, 150, 230)):
        api.meal(i, v)
    assert api.check().json() == {"status": "ready"}
    s, = api.pending()
    assert (s["parameter"], s["current_value"], s["proposed_value"], s["status"]) == ("icr", 10, 9, "pending_approval")
    assert sorted(c["result"] for c in s["evidence"]["cases"]) == ["high", "high", "high", "ok"] and s["evidence"]["rules_by"] == "TEST ONLY"
    assert api.check().json() == {"status": "no_change"} and len(api.pending()) == 1  # FR-SUG-001
    assert client.get("/api/v1/physician/patients", headers=people["h"]["A"]).json()[0]["pending_suggestions"] == 1
    assert any(n["type"] == "suggestion_new" and n["user_id"] == people["A"].id for n in repo.notifications)
    # TC-05: no patient endpoint mentions it
    day = datetime.now(timezone.utc).date()
    for path in ("/me", "/me/care-plan", "/me/therapy-settings", "/me/advice", f"/entries/timeline?day={day}"):
        assert "uggest" not in client.get("/api/v1" + path, headers=people["h"]["X"]).text
    assert api.mine()["current"]["icr"] == 10 and api.mine()["history"] == []


def test_lows_after_meals_suggest_a_higher_icr(api):
    api.setup()
    for i in range(3):
        api.meal(i, 60)
    api.check()
    assert [(s["parameter"], s["proposed_value"]) for s in api.pending()] == [("icr", 11)]


@pytest.mark.parametrize("before,after,proposed", [(300, 270, 45), (300, 110, 55), (300, 200, None)])
def test_corrections_suggest_a_new_isf(api, before, after, proposed):
    api.setup()
    for i in range(3):
        api.correction(i, before, after)  # 2 units with ISF 50 should lower by 100
    api.check()
    assert [(s["parameter"], s["proposed_value"]) for s in api.pending()] == ([("isf", proposed)] if proposed else [])


@pytest.mark.parametrize("case", ["too_few", "wrong_dose", "exercise", "illness", "mixed", "any_low", "old_value"])
def test_no_suggestion_when_the_cases_do_not_show_it(api, client, people, case):
    api.setup()
    more = {"exercise": {"exercise": {"type": "Football", "duration_min": 60}}, "illness": {"notes": {"text": "fever"}}}.get(case, {})
    for i in range(2 if case == "too_few" else 4):
        api.meal(i, 60 if case == "mixed" and i == 0 else 240, units=3 if case == "wrong_dose" else 6, **more)
    if case == "any_low":
        add(client, people, 60, 5 * 1440)
    if case == "old_value":
        api.backdate(0)
    assert api.check().json() == {"status": "no_change"} and api.pending() == []


def test_dose_with_the_check_before_the_meal_and_an_extra_dose_after_it(api, client, people):
    """The meal's dose is saved with the reading before it. The extra dose, taken because of the high reading, is not part of it."""
    api.setup()
    for day in range(3):
        at = day * 1440 + 30
        add(client, people, 110, at + 155, context="pre_meal", insulin=[{"kind": "rapid", "units": 6}])
        add(client, people, 240, at, context="post_meal", meals=[{"description": "Rice", "carbs_g": 60, "eaten_at": now_iso(at + 150)}],
            insulin=[{"kind": "rapid", "units": 3}])
    assert api.check().json() == {"status": "ready"}
    s, = api.pending()
    assert s["parameter"] == "icr" and [c["units"] for c in s["evidence"]["cases"]] == [6, 6, 6]


def test_two_readings_after_one_meal_count_once(api, client, people):
    api.setup()
    for minutes in (0, 20, 40):
        meal = {"eaten_at": now_iso(180), "description": "Rice", "carbs_g": 60}
        add(client, people, 240, minutes, context="post_meal", meals=[meal], insulin=[{"kind": "rapid", "units": 6, "taken_at": meal["eaten_at"]}])
    assert api.check().json() == {"status": "no_change"}


def test_suggestion_stays_in_the_signed_range(api):
    api.setup(icr=10)
    api.rules(min_value=9.5)
    for i in range(3):
        api.meal(i, 240)
    api.check()
    assert api.pending()[0]["proposed_value"] == 9.5


def test_needs_values_and_limits(api, client, people):
    link(client, people), api.rules()
    assert api.check().json() == {"status": "values_not_set"}
    api.put(icr=10, version=0)
    assert api.check().json() == {"status": "limits_not_set"}


# ---------------- the decision (FR-20, Appendix B)
def suggested(api):
    api.setup()
    for i in range(3):
        api.meal(i, 240)
    api.check()
    return api.pending()[0]["id"]


def test_edit_and_approve_creates_a_version(api, repo):  # TC-06
    id_ = suggested(api)
    assert api.decide(id_, action="approve").status_code == 400  # the number must be sent
    r = api.decide(id_, action="approve", value=500)
    assert r.status_code == 422 and r.json()["error"]["code"] == "outside_range" and len(api.pending()) == 1
    done = api.decide(id_, action="approve", value=9.5).json()
    assert (done["status"], done["approved_value"], done["proposed_value"]) == ("approved", 9.5, 9)
    m = api.mine()
    assert (m["current"]["icr"], m["current"]["isf"], len(m["history"])) == (9.5, 50, 1)
    assert api.decide(id_, action="approve", value=9).status_code == 409 and api.decide(id_, action="reject").status_code == 409
    entries = repo._all("select * from audit_log") if hasattr(repo, "dsn") else repo.audit_log
    log = [a for a in entries if a["action"] == "suggestion.approve"]
    assert len(log) == 1 and log[0]["details"]["edited"] is True
    api.backdate(0)
    assert api.check().json() == {"status": "no_change"}  # the old readings belong to the old value


def test_reject_changes_nothing_and_is_not_repeated(api):
    id_ = suggested(api)
    assert api.decide(id_, action="reject", note="  He had a cold  ").json()["note"] == "He had a cold"
    assert api.mine()["current"]["icr"] == 10 and api.pending() == []
    assert api.check().json() == {"status": "no_change"}


def test_new_value_supersedes_only_its_own_suggestion(api):
    id_ = suggested(api)
    api.put(icr=10, isf=60, version=1)
    assert len(api.pending()) == 1
    api.put(icr=12, isf=60, version=2)
    assert api.pending() == [] and api.decide(id_, action="approve", value=9).status_code == 409 and api.mine()["current"]["icr"] == 12


def test_ending_care_cancels_it_and_a_new_physician_never_sees_it(api, client, people):
    id_ = suggested(api)
    link_id = client.get("/api/v1/physician/patients", headers=people["h"]["A"]).json()[0]["link_id"]
    client.patch(f"/api/v1/links/{link_id}", json={"end_now": True}, headers=people["h"]["A"])
    assert api.decide(id_, action="approve", value=9).status_code == 403
    link(client, people, "B")
    seen = api.get("B").json()
    assert seen["suggestions"] == [] and seen["history"][0]["icr"] == 10
    assert api.decide(id_, "B", action="approve", value=9).status_code == 409


def test_expires_after_14_days(api, repo):
    id_ = suggested(api)
    old = datetime.now(timezone.utc) - timedelta(days=15)
    if hasattr(repo, "dsn"):
        repo._exec("update suggestions set created_at = %s", (old,))
    else:
        repo.suggestions[0].created_at = old
    assert api.decide(id_, action="approve", value=9).status_code == 409 and api.pending() == [] and api.mine()["current"]["icr"] == 10
