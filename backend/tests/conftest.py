import os
from datetime import datetime, timedelta, timezone
from pathlib import Path

import jwt
import pytest

os.environ["USE_MEMORY_REPO"] = "true"
os.environ["SUPABASE_JWT_SECRET"] = "test-secret-at-least-32-characters-long"

from fastapi.testclient import TestClient  # noqa: E402

from app import deps  # noqa: E402
from app.main import app  # noqa: E402
from app.models import Role  # noqa: E402
from app.repo import MemoryRepo  # noqa: E402


def token_for(user_id) -> str:
    return jwt.encode({"sub": str(user_id), "aud": "authenticated",
                       "exp": datetime.now(timezone.utc) + timedelta(hours=1)},
                      os.environ["SUPABASE_JWT_SECRET"], algorithm="HS256")


PG_URL = os.getenv("TEST_DATABASE_URL")  # e.g. postgresql://postgres@localhost:5433/insulink_test (fresh DB)
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def _fresh_pg():
    import psycopg
    with psycopg.connect(PG_URL, autocommit=True) as c:
        c.execute("drop schema if exists public cascade; drop schema if exists auth cascade; create schema public;")
        migrations = sorted(Path(ROOT, "supabase/migrations").glob("*.sql"))
        for f in (Path(ROOT, "supabase/tests/auth_stub.sql"), *migrations):
            c.execute(f.read_text(encoding="utf-8"))
    from app.pg_repo import PostgresRepo
    return PostgresRepo(PG_URL)


@pytest.fixture(params=["memory"] + (["postgres"] if PG_URL else []))
def repo(request):
    r = MemoryRepo() if request.param == "memory" else _fresh_pg()
    deps._repo = r
    yield r
    deps._repo = None


@pytest.fixture
def client(repo):
    return TestClient(app)


@pytest.fixture
def use_ai():
    """use_ai(FakeAI(...)) replaces Groq and Gemini for one test."""
    def use(fake):
        app.dependency_overrides[deps.get_ai] = lambda: fake
        return fake
    yield use
    app.dependency_overrides.pop(deps.get_ai, None)


@pytest.fixture
def people(repo):
    """Physician A, physician B, patient X, patient Y with auth headers."""
    a = repo.add_user(Role.physician, "Dr. A")
    b = repo.add_user(Role.physician, "Dr. B")
    x = repo.add_user(Role.patient, "Patient X")
    y = repo.add_user(Role.patient, "Patient Y")
    for patient in (x, y):  # most tests are not about the consent for AI services abroad
        repo.add_consent(patient.id, "cross_border", "1.0")
    h = {k: {"Authorization": f"Bearer {token_for(u.id)}"} for k, u in {"A": a, "B": b, "X": x, "Y": y}.items()}
    return {"A": a, "B": b, "X": x, "Y": y, "h": h}


def link(client, people, physician="A", patient="X", **plan):
    body = {"patient_name": people[patient].name, **plan}
    r = client.post("/api/v1/physician/patients", json=body, headers=people["h"][physician])
    assert r.status_code == 201, r.text
    code = r.json()["code"]
    j = client.post("/api/v1/links/join", json={"code": code, "accept_plan_and_price": True, "consent_text_version": "1.0"},
                    headers=people["h"][patient])
    assert j.status_code == 200, j.text
    return j.json()


def now_iso(minutes_ago: int = 0) -> str:
    return (datetime.now(timezone.utc) - timedelta(minutes=minutes_ago)).isoformat()
