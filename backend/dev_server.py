"""Local demo server: the real API plus a stand-in for Supabase sign-in. For your computer only.

    cd backend
    .venv\\Scripts\\python.exe dev_server.py

Everything is kept in memory and lost when it stops. Emails are not checked. Two accounts with invented data are ready:
DEMO_DOCTOR and DEMO_PATIENT below. Voice, photo and summaries use GROQ_API_KEY and GEMINI_API_KEY from backend/.env;
a missing key is replaced by a stand-in that answers with fixed DEMO text. Send only invented data to the free AI plans.
Never deploy this file: Render runs app.main:app, which has none of this.
"""
from __future__ import annotations

import json
import os
import random
import re
import secrets
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path
from uuid import UUID, uuid4

from dotenv import dotenv_values

# Set before the app loads: demo data only, never the real database.
os.environ["USE_MEMORY_REPO"] = "true"
os.environ["SUPABASE_JWT_SECRET"] = SECRET = secrets.token_hex(32)

for key, value in dotenv_values(Path(__file__).with_name(".env")).items():
    if key.startswith(("GROQ_", "GEMINI_")) and value:  # only the AI settings, never the database
        os.environ[key] = value

import jwt  # noqa: E402
import uvicorn  # noqa: E402
from fastapi import Request  # noqa: E402
from fastapi.responses import JSONResponse  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from app import deps  # noqa: E402
from app.main import app  # noqa: E402
from app.models import CarePlanIn, Role, ListingIn, RuleIn, TherapyIn, ThresholdsIn  # noqa: E402
from app.repo import Link, MemoryRepo  # noqa: E402
from app.services.ai_client import GroqGeminiServices  # noqa: E402
from app.services.foods import read_table  # noqa: E402
from app.services.therapy import Rules  # noqa: E402

PORT = int(os.getenv("PORT", "8000"))
DEMO_DOCTOR = ("doctor@demo.test", "demo-doctor")  # work only on this local demo server
DEMO_PATIENT = ("patient@demo.test", "demo-patient")
DEMO_NEW_PATIENT = ("new-patient@demo.test", "demo-patient")  # to try the doctor search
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
                condition="above", value_mgdl=250, message="رسالة تجريبية من الطبيب."))
        return link


repo = DemoRepo()
deps._repo = repo
for row in read_table():
    repo.add_food(row["name_ar"], row["name_en"], row["portion"], float(row["carbs_g"]))
doctor = repo.add_user(Role.physician, "د. تجريبي")
for user, row in ((doctor, ("endocrinology", "bethlehem", "عيادة تجريبية أ", "أتابع مرضى السكري من النوع الأول. (بيانات تجريبية)")),
                  (repo.add_user(Role.physician, "د. سارة (تجريبي)"), ("pediatric", "ramallah", "عيادة تجريبية ب", None)),
                  (repo.add_user(Role.physician, "د. خالد (تجريبي)"), ("internal", "hebron", "عيادة تجريبية ج", "أستقبل المرضى الجدد. (بيانات تجريبية)")),
                  (repo.add_user(Role.physician, "د. ليلى (تجريبي)"), ("endocrinology", "nablus", "عيادة تجريبية د", None))):
    repo.save_listing(user.id, ListingIn(specialty=row[0], governorate=row[1], workplace=row[2], about=row[3]))
    repo.approve_listing(user.id, True)


class DemoAI(GroqGeminiServices):
    """Uses the real services where there is a key. Without one: fixed answers that say DEMO. Nothing is recognised."""

    async def transcribe(self, audio, extension):
        if self.groq_key:
            return await super().transcribe(audio, extension)
        return "تجربة دون ذكاء اصطناعي: قست السكر 185 بعد الغدا، أكلت صحن مقلوبة، وأخذت إنسولين سريع، ومشيت نص ساعة"

    async def extract_json(self, prompt, text, schema, jpeg=None):
        if self.gemini_key:
            return await super().extract_json(prompt, text, schema, jpeg)
        if jpeg is not None:
            missing = {"found": False}
            return json.dumps({"value": {"found": True, "value": 142}, "unit": {"found": True, "value": "mg/dL"},
                               "date": missing, "time": missing, "range_flag": missing})
        maqluba = re.search(r"^(\d+) \| مقلوبة", prompt, re.M)  # its row in the food table
        return json.dumps({"reading": {"value": 185, "unit": None, "meter_flag": None, "context": "post_meal", "meal_name": "lunch", "measured_at": None},
                           "meals": [{"description": "مقلوبة", "portion": "صحن", "portions": 1, "food_ref": maqluba and int(maqluba[1]), "carbs_g_said": None, "eaten_at": None}],
                           "exercise": {"type": "مشي", "duration_min": 30, "intensity": None, "started_at": None},
                           "insulin": [{"kind": "rapid", "units": None, "taken_at": None}],
                           "notes": {"text": "نص تجريبي ثابت، وليس ما قلته", "is_medical": False}})

    async def summarize(self, prompt, text, schema):
        if self.gemini_key:
            return await super().summarize(prompt, text, schema)
        d = json.loads(text)
        if "advice" in schema["properties"]:
            active = [r["no"] for r in d["abnormal_readings"] if r["type"] == "low" and any(e["what"] == "exercise" for e in r["recorded_before"])]
            ate = [r["no"] for r in d["abnormal_readings"] if r["type"] == "high" and r["recorded_before"]]
            ar = "Arabic" in prompt
            return json.dumps({"advice": [
                {"category": "exercise", "readings": active, "text": "تجربة: تناول وجبة خفيفة قبل الرياضة، وافحص السكر بعدها." if ar else
                 "DEMO: Have a snack before exercise, and check your glucose afterwards."},
                {"category": "food", "readings": ate, "text": "تجربة: جرّب حصة أصغر من الأرز أو الخبز على الغداء، وأضف السلطة." if ar else
                 "DEMO: Try a smaller portion of rice or bread at lunch, and add a salad."}]})
        return json.dumps({"summary": (
            f"DEMO (بدون مفتاح Gemini): {d['abnormal_readings']} قراءات غير طبيعية من {d['readings_in_period']}." if "Arabic" in prompt else
            f"DEMO text (no Gemini key): {d['abnormal_readings']} of {d['readings_in_period']} readings were abnormal, "
            f"{d['low_readings']} low and {d['high_readings']} high.")})


_s = deps.get_settings()
demo_ai = DemoAI(_s.groq_api_key, _s.gemini_api_key, _s.groq_stt_model, _s.gemini_extract_model, summary_model=_s.gemini_summary_model)
app.dependency_overrides[deps.get_ai] = lambda: demo_ai


# Invented numbers so that the approval screen can be shown. Not medical: the real rules are in app/therapy_rules.json.
_demo = {"min_value": 5, "max_value": 100, "days": 21, "min_cases": 5, "check_from_hours": 1, "check_to_hours": 4, "margin_percent": 20,
         "share_percent": 55, "max_lows": 10, "step_percent": 10}
demo_rules = Rules.model_validate({"approved_by": "DEMO numbers, not medical", "approved_on": "2026-01-01", "icr": _demo, "isf": _demo})
app.dependency_overrides[deps.get_rules] = lambda: demo_rules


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
    plan = CarePlanIn(patient_name="مريض جديد", delivery={"mode": "daily", "time": "20:00"},
                      price={"amount": 150, "currency": "ILS", "period": "per_month"})
    return {"code": repo.create_care_plan(doctor.id, plan)[1].code}


def fill_with_invented_data() -> None:
    """The two demo accounts and four weeks of invented readings, entered through the real API."""
    accounts[DEMO_DOCTOR[0]] = {"id": str(doctor.id), "password": DEMO_DOCTOR[1]}
    accounts[DEMO_PATIENT[0]] = {"id": str(uuid4()), "password": DEMO_PATIENT[1]}
    accounts[DEMO_NEW_PATIENT[0]] = {"id": str(uuid4()), "password": DEMO_NEW_PATIENT[1]}  # has no physician yet
    new = TestClient(app, headers={"Authorization": "Bearer " + session(DEMO_NEW_PATIENT[0])["access_token"]})
    new.post("/api/v1/me/profile", json={"role": "patient", "full_name": "مريض جديد (تجريبي)", "accept_processing": True, "consent_text_version": "1.0"}).raise_for_status()
    api = TestClient(app, headers={"Authorization": "Bearer " + session(DEMO_PATIENT[0])["access_token"]})

    def post(path: str, body: dict) -> None:
        r = api.post("/api/v1" + path, json=body)
        assert r.status_code < 300, r.text

    post("/me/profile", {"role": "patient", "full_name": "مريض تجريبي", "accept_processing": True, "consent_text_version": "1.0"})
    post("/consents", {"type": "cross_border", "text_version": "1.0"})
    plan = CarePlanIn(patient_name="مريض تجريبي", care_end=(datetime.now() + timedelta(days=60)).date())
    post("/links/join", {"code": repo.create_care_plan(doctor.id, plan)[1].code, "accept_plan_and_price": True, "consent_text_version": "1.0"})
    rng, now = random.Random(7), datetime.now(timezone.utc)
    for day in range(28, -1, -1):
        for hour, context, usual in ((7, "fasting", 115), (13, "pre_meal", 120), (15, "post_meal", 165), (22, "bedtime", 135)):
            at = datetime.now(_s.timezone).replace(hour=hour, minute=rng.randrange(50), second=0, microsecond=0) - timedelta(days=day)
            if at > now:
                continue
            body = {"value": round(rng.gauss(usual, 22)), "context": context, "measured_at": at.isoformat(), "confirmed_extreme": True}
            if context in ("pre_meal", "post_meal"):
                body["meal_name"] = "lunch"
            if context == "post_meal":
                body["meals"] = [{"description": rng.choice(["مقلوبة", "مسخّن", "شوربة عدس"]), "carbs_g": rng.randrange(45, 90, 5),
                                  "eaten_at": (at - timedelta(minutes=90)).isoformat()}]
                if rng.random() < 0.8:
                    units = round(body["meals"][0]["carbs_g"] / 10)  # the demo ICR
                    body["insulin"] = [{"kind": "rapid", "units": units, "taken_at": (at - timedelta(minutes=95)).isoformat()}]
            if day in (2, 5) and context == "bedtime":
                body |= {"value": 58, "exercise": {"type": "كرة قدم", "duration_min": 60, "started_at": (at - timedelta(hours=3)).isoformat()}}
            if day == 3 and context == "post_meal":
                body |= {"value": 290, "notes": {"text": "حرارة منذ الصباح", "is_medical": True}}
            post("/entries/readings", body)
    patient = api.get("/api/v1/me").json()["id"]
    first = repo.save_therapy(UUID(patient), doctor.id, TherapyIn(icr=10, isf=50, version=0))
    first.approved_at = now - timedelta(days=29)  # as if set before the invented readings


if __name__ == "__main__":
    fill_with_invented_data()
    ai = ", ".join(f"{n}: {'your key' if k else 'DEMO answers'}" for n, k in (("Groq", _s.groq_api_key), ("Gemini", _s.gemini_api_key)))
    print(f"\n  Insulink demo server (nothing is saved)\n  Demo accounts:           see DEMO_DOCTOR and DEMO_PATIENT in dev_server.py\n  AI services:             {ai}\n  Physician code to join:  {new_code()['code']}"
          f"\n  More codes:              http://127.0.0.1:{PORT}/dev/code\n", file=sys.stderr, flush=True)
    uvicorn.run(app, host="127.0.0.1", port=PORT)
