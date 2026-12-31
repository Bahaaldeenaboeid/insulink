# Insulink

Cross-platform Type 1 diabetes monitoring and clinical decision-support system for Palestine.
Bethlehem University – Software Engineering capstone · Muhammad Ayyad (202303680) · Baha Aldeen Abu Eida (202303862) · Supervisor: Anas Samara

The full specification is in [`docs/SRS - Insulink v1.8.pdf`](docs/). Requirement IDs (FR-xx, NFR-xx) in the code refer to it.

## What is built so far

| Part | Requirements | Where |
|---|---|---|
| Database: 21 tables, row-level security on every table | FR-04, FR-23, NFR-06, NFR-08 | `supabase/migrations/` |
| Sign-up profile and consent | FR-01, FR-24 | `POST /api/v1/me/profile` |
| Care plan: period, delivery schedule, price, one-time code | FR-02 – FR-04 | `POST /api/v1/physician/patients`, `POST /api/v1/links/join`, `PATCH /api/v1/links/{id}` |
| Reading with meals, exercise, insulin and notes | FR-05, FR-07, FR-08 | `POST /api/v1/entries/readings` |
| Checks: 1–1500 mg/dL, confirm > 600 / < 40, HI/LO, mmol/L | FR-10 | `app/services/validation.py` |
| Voice entry, Arabic or English: fills a draft, the patient confirms | FR-09 | `POST /api/v1/ai/voice` |
| Meter photo: reads value, date and time, the patient confirms | FR-06 | `POST /api/v1/ai/meter-photo` |
| Timeline by day and hour | FR-11 | `GET /api/v1/entries/timeline` |
| Food search in the Palestinian food table ([docs/food-table.md](docs/food-table.md)) | FR-07 | `GET /api/v1/foods?q=` |
| Notifications, for both sides | FR-22, FR-03 | `GET /api/v1/notifications`, `POST /api/v1/notifications/read` |
| Limits and alerts set by the physician | FR-12 | `PUT /api/v1/patients/{id}/thresholds` |
| Physician instruction rules → pop-up for the patient | FR-13 | `/api/v1/patients/{id}/instruction-rules` |
| Data delivered on the physician's schedule; critical alerts at once | FR-03, BR-09 | `GET /api/v1/patients/{id}/readings` |
| Audit log | FR-23 | every change |
| Plan preview before joining | FR-03 | `POST /api/v1/links/preview` |
| Consent for AI services abroad; can be withdrawn at any time | FR-24, SRS 8.3 | `POST /api/v1/consents`, `DELETE /api/v1/consents/cross_border` |
| Report of abnormal readings with what was recorded before them, possible reasons by fixed rules, and an AI-worded summary | FR-17, FR-18 | `POST /api/v1/patients/{id}/reports` |
| Unusual readings for this patient (Isolation Forest, runs on the server) | FR-15 | `GET /api/v1/patients/{id}/unusual` |
| Alerts open / reviewed; patient list with critical patients first | FR-16, FR-ANA-003 | `GET /api/v1/physician/patients` |
| **Patient app** (Flutter, Arabic only): account and consent, join a physician, new reading by typing, **voice** or **meter photo**, instruction pop-up, timeline | FR-01, FR-03, FR-05 – FR-11, FR-13, FR-24 | `client/` |
| Lifestyle advice: AI drafts (food, exercise, routine), the physician corrects and approves, only then the patient sees it. Never insulin, medicines or amounts | not in the SRS yet | `/api/v1/patients/{id}/advice`, `GET /api/v1/me/advice` |
| ICR and ISF: set by the physician; suggestions by fixed rules, locked until the physician approves, edits or rejects; the patient sees approved values and their history | FR-19 – FR-21, BR-01, BR-02, BR-04 | `/api/v1/patients/{id}/therapy`, `/api/v1/patients/{id}/suggestions`, `GET /api/v1/me/therapy-settings` |
| Check alarms: daily times chosen by the patient, kept on the phone, ring without internet and after a restart (Android) | not in the SRS yet | `client/lib/alarms.dart` |
| **Physician dashboard** (same app, in the browser; Arabic or English): patients, care plans and codes, charts, limits, instructions, report with print / PDF | FR-02 – FR-04, FR-12, FR-13, FR-15 – FR-18 | `client/lib/screens/doctor/` |

Not built yet: daily pattern detection (FR-14), a daily check for ICR/ISF suggestions (they are checked when the physician opens the page), push notifications, export and deletion.
In the app: offline entries.

## Run the backend on your computer

**Windows** (creates `.venv`, installs the packages and runs the tests; Python 3.11 – 3.13):

```powershell
cd backend
powershell -ExecutionPolicy Bypass -File .\setup_windows.ps1
.\.venv\Scripts\python.exe -m uvicorn app.main:app --reload
```

**Linux / macOS:**

```bash
cd backend
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
uvicorn app.main:app --reload
```

Open http://127.0.0.1:8000/docs to try every endpoint. Without `DATABASE_URL` the API uses an in-memory store (data is lost on restart).

To use real keys locally, copy `.env.example` to `.env` (Git ignores it), fill it in, and add `--env-file .env` to the `uvicorn` command.

## Run the app on your computer

No Supabase account is needed: `dev_server.py` runs the real API with a stand-in for sign-in and a demo physician.
It keeps everything in memory, so use invented data. In one terminal:

```powershell
cd backend
.\.venv\Scripts\python.exe dev_server.py
```

Two demo accounts with four weeks of invented data are ready, a physician and a patient: see `DEMO_DOCTOR` and
`DEMO_PATIENT` in `dev_server.py`. It also prints a code for joining the demo physician with a new account.
With `GROQ_API_KEY` and `GEMINI_API_KEY` in `backend/.env` it uses the real AI services; without them it shows fixed
answers marked DEMO. In a second terminal:

```powershell
cd client
flutter run -d edge
```

The website is for physicians only. For the patient app, use `flutter run` with an Android emulator open. With real servers, add
`--dart-define=API_URL=https://… --dart-define=SUPABASE_URL=https://… --dart-define=SUPABASE_ANON_KEY=…`
(only the public anon key, never the service-role key).

## AI services: voice, meter photo and report summary

1. Get free keys: [Groq](https://console.groq.com/keys) (speech to text) and [Gemini](https://aistudio.google.com/apikey) (fills the fields, reads the photo, words the summary).
2. Put them in `backend/.env` as `GROQ_API_KEY` and `GEMINI_API_KEY` (on Render: Environment Variables).
3. **Send only fake test data** while the free tiers are used (SRS 8.3).

Patients and physicians need no keys of their own; the keys stay on the server. The patient agrees once before anything is sent.
The summary request has no name, no id and no free-text notes. A summary with a number that is not in the report is discarded.
**ICR/ISF suggestions are off** until partner physicians fill in and sign the rules: see [docs/icr-isf-rules.md](docs/icr-isf-rules.md).
Advice drafts get no insulin data. A draft with a number, a word about insulin or medicines, or fewer than two low or two high readings
behind it is discarded (`backend/app/services/advice.py`). The word check is a safety net; the physician's approval is the real control.

The two entry endpoints only return a draft. The app shows it, the patient corrects and confirms it, and the app then sends
`POST /api/v1/entries/readings` with `"confirmed": true`. Without that, entries filled in by voice or photo are rejected.
Carbohydrates come only from the `food_items` table or from the patient, never from the AI. Without keys the
endpoints answer 503 and the patient types the entry (NFR-10).

## Tests

The tests use a fake AI service, so they need no keys.

```bash
cd backend
pytest -q                                  # in-memory store
TEST_DATABASE_URL=postgresql://postgres:postgres@localhost:5432/insulink_test pytest -q   # also on PostgreSQL (empty test database!)
```

Patient app (in `client/`): `flutter analyze` and `flutter test`.

Row-level security tests (plain PostgreSQL):

```bash
psql -d rls_test -f supabase/tests/auth_stub.sql -f supabase/migrations/0001_init.sql -f supabase/migrations/0002_advice.sql -f supabase/migrations/0003_meal_name.sql -f supabase/migrations/0004_doctor_search.sql -f supabase/tests/rls_test.sql
```

GitHub Actions runs all of these on every push (`.github/workflows/ci.yml`).

## Approve physicians for the doctor search

Patients can find a physician only after the team has checked who it is. In `backend/`, `python approve_physician.py` shows who is
waiting, `python approve_physician.py doctor@example.com` approves, and `--remove` before the email takes the approval back.

## Set up Supabase and Render

1. **Supabase:** create a project → SQL Editor → paste and run `supabase/migrations/0001_init.sql`, then `0002_advice.sql`, `0003_meal_name.sql` and `0004_doctor_search.sql` from the same folder, in this order.
   Do **not** run `supabase/tests/auth_stub.sql` on Supabase.
2. **Supabase:** Authentication → URL Configuration → set *Site URL* to the address of the web app (step 3), so that the
   confirmation email leads back to it.
3. **Render:** New → Blueprint → choose this repository (`render.yaml`). Fill in the environment variables from `backend/.env.example`
   (`DATABASE_URL` = Supabase "Session pooler" connection string, `SUPABASE_URL`, `SUPABASE_JWT_SECRET`, `GROQ_API_KEY`, `GEMINI_API_KEY`).
   It creates two free services: `insulink-api` (backend) and `insulink-app` (web app and physician dashboard). For `insulink-app` fill in
   `API_URL` (the address of `insulink-api`), `SUPABASE_URL` and `SUPABASE_ANON_KEY` (the **public** key, never the service-role key).
4. **Keep-alive:** in GitHub → Settings → Secrets → Actions, add `API_URL` (your Render address). The daily workflow pings `/health` (NFR-04).

Never put keys or passwords in the code; use environment variables.
