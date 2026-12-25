# Insulink

Cross-platform Type 1 diabetes monitoring and clinical decision-support system for Palestine.
Bethlehem University – Software Engineering capstone · Muhammad Ayyad (202303680) · Baha Aldeen Abu Eida (202303862) · Supervisor: Anas Samara

The full specification is in [`docs/SRS - Insulink v1.8.pdf`](docs/). Requirement IDs (FR-xx, NFR-xx) in the code refer to it.

## What is built so far (weeks 1–2 of the SRS plan)

| Part | Requirements | Where |
|---|---|---|
| Database: 20 tables, row-level security on every table | FR-04, FR-23, NFR-06, NFR-08 | `supabase/migrations/0001_init.sql` |
| Sign-up profile and consent | FR-01, FR-24 | `POST /api/v1/me/profile` |
| Care plan: period, delivery schedule, price, one-time code | FR-02 – FR-04 | `POST /api/v1/physician/patients`, `POST /api/v1/links/join`, `PATCH /api/v1/links/{id}` |
| Reading with meals, exercise, insulin and notes | FR-05, FR-07, FR-08 | `POST /api/v1/entries/readings` |
| Checks: 1–1500 mg/dL, confirm > 600 / < 40, HI/LO, mmol/L | FR-10 | `app/services/validation.py` |
| Voice entry, Arabic or English: fills a draft, the patient confirms | FR-09 | `POST /api/v1/ai/voice` |
| Meter photo: reads value, date and time, the patient confirms | FR-06 | `POST /api/v1/ai/meter-photo` |
| Timeline by day and hour | FR-11 | `GET /api/v1/entries/timeline` |
| Limits and alerts set by the physician | FR-12 | `PUT /api/v1/patients/{id}/thresholds` |
| Physician instruction rules → pop-up for the patient | FR-13 | `/api/v1/patients/{id}/instruction-rules` |
| Data delivered on the physician's schedule; critical alerts at once | FR-03, BR-09 | `GET /api/v1/patients/{id}/readings` |
| Audit log | FR-23 | every change |
| Plan preview before joining | FR-03 | `POST /api/v1/links/preview` |
| **Patient app** (Flutter, Arabic and English): account and consent, join a physician, new reading with meals, exercise, insulin and notes, instruction pop-up, timeline | FR-01, FR-03, FR-05, FR-07, FR-08, FR-10, FR-11, FR-13, FR-24 | `client/` |

Not built yet: the Palestinian food table contents (FR-07), pattern detection and reports (FR-14 – FR-18), ICR/ISF suggestions and approval (FR-19 – FR-21), push notifications, export/deletion and the doctor dashboard.
In the app: voice and meter-photo screens, food search, offline entries, notifications.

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

## Run the patient app on your computer

No Supabase account is needed: `dev_server.py` runs the real API with a stand-in for sign-in and a demo physician.
It keeps everything in memory, so use invented data. In one terminal:

```powershell
cd backend
.\.venv\Scripts\python.exe dev_server.py
```

It prints a code for joining the demo physician. In a second terminal:

```powershell
cd client
flutter run -d edge
```

Use `flutter run` with an Android emulator open for the phone version. With real servers, add
`--dart-define=API_URL=https://… --dart-define=SUPABASE_URL=https://… --dart-define=SUPABASE_ANON_KEY=…`
(only the public anon key, never the service-role key).

## Voice and meter photo (AI services)

1. Get free keys: [Groq](https://console.groq.com/keys) (speech to text) and [Gemini](https://aistudio.google.com/apikey) (fills the fields).
2. Put them in `backend/.env` as `GROQ_API_KEY` and `GEMINI_API_KEY` (on Render: Environment Variables).
3. **Send only fake test data** while the free tiers are used (SRS 8.3).

The AI endpoints only return a draft. The app shows it, the patient corrects and confirms it, and the app then sends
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
psql -d rls_test -f supabase/tests/auth_stub.sql -f supabase/migrations/0001_init.sql -f supabase/tests/rls_test.sql
```

GitHub Actions runs all of these on every push (`.github/workflows/ci.yml`).

## Set up Supabase and Render

1. **Supabase:** create a project → SQL Editor → paste and run `supabase/migrations/0001_init.sql`.
   Do **not** run `supabase/tests/auth_stub.sql` on Supabase.
2. **Render:** New → Blueprint → choose this repository (`render.yaml`). Fill in the environment variables from `backend/.env.example`
   (`DATABASE_URL` = Supabase "Session pooler" connection string, `SUPABASE_URL`, `SUPABASE_JWT_SECRET`).
3. **Keep-alive:** in GitHub → Settings → Secrets → Actions, add `API_URL` (your Render address). The daily workflow pings `/health` (NFR-04).

Never put keys or passwords in the code; use environment variables.
