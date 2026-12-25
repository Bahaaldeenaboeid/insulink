"""Local demo server: the real API plus a stand-in for Supabase sign-in. For your computer only.

    cd backend
    .venv\\Scripts\\python.exe dev_server.py

Everything is kept in memory and lost when it stops. Emails are not checked and there is one demo physician.
Never deploy this file: Render runs app.main:app, which has none of this.
"""
from __future__ import annotations

import os
import secrets
import sys
from datetime import datetime, timedelta, timezone
from uuid import uuid4

# Set before the app loads: demo data only, never the real database.
os.environ["USE_MEMORY_REPO"] = "true"
os.environ["SUPABASE_JWT_SECRET"] = SECRET = secrets.token_hex(32)

import jwt  # noqa: E402
import uvicorn  # noqa: E402
from fastapi import Request  # noqa: E402
from fastapi.responses import JSONResponse  # noqa: E402

from app import deps  # noqa: E402
from app.main import app  # noqa: E402
from app.models import CarePlanIn, Role, RuleIn, ThresholdsIn  # noqa: E402
from app.repo import Link, MemoryRepo  # noqa: E402

PORT = int(os.getenv("PORT", "8000"))
accounts: dict[str, dict] = {}  # email -> {id, password}
refresh_tokens: dict[str, str] = {}  # token -> email


class DemoRepo(MemoryRepo):
    """The demo physician sets limits and one instruction as soon as a patient joins."""

    def update_link(self, link: Link) -> Link:
        super().update_link(link)
        if link.status == "active" and link.patient_id and link.patient_id not in self.thresholds:
            self.save_thresholds(link.patient_id, link.physician_id,
                                 ThresholdsIn(critical_low=54, low=70, high=180, critical_high=250, post_meal_high=160))
            self.save_rule(link.patient_id, link.physician_id, RuleIn(
                condition="above", value_mgdl=250, message="DEMO: رسالة تجريبية من الطبيب – demo message from the physician."))
        return link


repo = DemoRepo()
deps._repo = repo
doctor = repo.add_user(Role.physician, "Dr. Demo")


def error(status: int, code: str, message: str) -> JSONResponse:
    return JSONResponse(status_code=status, content={"code": status, "error_code": code, "msg": message})


def session(email: str) -> dict:
    refresh = secrets.token_urlsafe(16)
    refresh_tokens[refresh] = email
    user_id = accounts[email]["id"]
    access = jwt.encode({"sub": user_id, "email": email, "aud": "authenticated",
                         "exp": datetime.now(timezone.utc) + timedelta(hours=1)}, SECRET, algorithm="HS256")
    return {"access_token": access, "refresh_token": refresh, "expires_in": 3600, "token_type": "bearer",
            "user": {"id": user_id, "email": email}}


@app.post("/auth/v1/signup", tags=["local demo only"])
async def signup(request: Request):
    body = await request.json()
    email = body["email"].strip().lower()
    if email in accounts:
        return error(422, "user_already_exists", "User already registered")
    if len(body["password"]) < 8:
        return error(422, "weak_password", "Password is too short")
    accounts[email] = {"id": str(uuid4()), "password": body["password"]}
    return session(email)


@app.post("/auth/v1/token", tags=["local demo only"])
async def token(request: Request, grant_type: str):
    body = await request.json()
    if grant_type == "refresh_token":
        email = refresh_tokens.pop(body["refresh_token"], None)
        return session(email) if email else error(400, "refresh_token_not_found", "Invalid Refresh Token")
    email = body["email"].strip().lower()
    if email not in accounts or accounts[email]["password"] != body["password"]:
        return error(400, "invalid_credentials", "Invalid login credentials")
    return session(email)


@app.get("/dev/code", tags=["local demo only"])
def new_code() -> dict:
    """A fresh registration code from the demo physician."""
    plan = CarePlanIn(patient_name="Demo patient", delivery={"mode": "daily", "time": "20:00"},
                      price={"amount": 150, "currency": "ILS", "period": "per_month"})
    return {"code": repo.create_care_plan(doctor.id, plan)[1].code}


if __name__ == "__main__":
    print(f"\n  Insulink demo server (nothing is saved)\n  Physician code to join:  {new_code()['code']}"
          f"\n  More codes:              http://127.0.0.1:{PORT}/dev/code\n", file=sys.stderr, flush=True)
    uvicorn.run(app, host="127.0.0.1", port=PORT)
