"""The Palestinian food table (FR-07, FR-LOG-005)."""
import pytest

from app.models import Role
from app.services import foods as table
from .conftest import PG_URL, token_for


@pytest.fixture
def ask(client, repo):
    for f in table.read_table():
        repo.add_food(f["name_ar"], f["name_en"], f["portion"], float(f["carbs_g"]))
    user = repo.add_user(Role.patient, "Lina")

    def get(q=""):
        r = client.get("/api/v1/foods", params={"q": q}, headers={"Authorization": f"Bearer {token_for(user.id)}"})
        assert r.status_code == 200, r.text
        return r.json()
    return get


def test_every_row_is_complete():
    rows = table.read_table()
    assert len(rows) >= 50
    for key in ("name_ar", "name_en"):
        assert len({r[key] for r in rows}) == len(rows)
    for r in rows:
        assert all(r[k].strip() == r[k] != "" for k in ("name_ar", "name_en", "portion", "source")), r
        assert 0 < float(r["carbs_g"]) <= 100, r
        assert not any("a" <= c <= "z" for c in (r["name_ar"] + r["portion"]).lower()), r  # patients see only Arabic


def test_maqluba_is_found_with_portion_and_carbs(ask):
    (f,) = ask("مقلوبة")
    assert (f["name_en"], f["portion"], f["carbs_g"]) == ("Maqluba", "صحن فيه كوب أرز مطبوخ", 50)


@pytest.mark.parametrize("q,name", [("المقلوبه", "Maqluba"), ("maql", "Maqluba"), ("مسخن", "Musakhan"), ("ورق عنب", "Stuffed vine leaves with meat and rice"),
                                    ("كنافه", "Knafeh"), ("ارز بالحليب", "Rice pudding")])
def test_spelling_does_not_matter(ask, q, name):
    assert ask(q)[0]["name_en"] == name


def test_no_match_all_and_sign_in(ask, client):
    assert ask("سوشي") == []
    assert len(ask()) == len(table.read_table())
    assert client.get("/api/v1/foods").status_code in (401, 403)


@pytest.mark.skipif(not PG_URL, reason="needs PostgreSQL")
def test_the_table_can_be_saved_again_without_copies(repo):
    if type(repo).__name__ != "PostgresRepo":
        pytest.skip("PostgreSQL only")
    from seed_foods import seed
    old = repo.add_food("قديم", "Maqluba", "x", 1)
    n = seed(PG_URL)
    assert seed(PG_URL) == n == len(repo.list_foods())
    assert next(f for f in repo.list_foods() if f.name_en == "Maqluba").carbs_g == 50
    assert next(f for f in repo.list_foods() if f.name_en == "Maqluba").id == old.id
