-- Insulink – initial database schema (SRS v1.8, Section 5.3 and Appendix F)
-- Target: Supabase PostgreSQL. 20 tables, row-level security (RLS) on every table.
-- All times are stored in UTC (timestamptz).

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------------
-- Enumerations
-- ---------------------------------------------------------------------------
create type user_role        as enum ('patient', 'physician');
create type ui_language      as enum ('ar', 'en');
create type glucose_unit     as enum ('mg/dL', 'mmol/L');
create type reading_context  as enum ('fasting', 'pre_meal', 'post_meal', 'bedtime', 'night', 'other');
create type entry_source     as enum ('text', 'voice', 'photo');
create type range_flag       as enum ('none', 'above_range', 'below_range');
create type link_status      as enum ('pending', 'active', 'ended');
create type delivery_mode    as enum ('realtime', 'daily', 'weekdays', 'weekly');
create type price_period     as enum ('per_month', 'per_week', 'per_care_period');
create type insulin_kind     as enum ('rapid', 'basal');
create type intensity        as enum ('low', 'moderate', 'high');
create type rule_condition   as enum ('above', 'below');
create type alert_type       as enum ('extreme', 'limit', 'pattern', 'outlier');
create type alert_severity   as enum ('critical', 'warning', 'watch', 'info');
create type alert_status     as enum ('open', 'reviewed');
create type therapy_param    as enum ('icr', 'isf');
create type suggestion_status as enum ('pending_approval', 'approved', 'rejected', 'superseded', 'cancelled', 'expired');
create type consent_type     as enum ('processing', 'sharing', 'cross_border');

-- ---------------------------------------------------------------------------
-- 1. users – profile row for every Supabase auth user (FR-01)
-- ---------------------------------------------------------------------------
create table users (
  id          uuid primary key references auth.users(id) on delete cascade,
  email       text not null unique,
  role        user_role not null,
  language    ui_language not null default 'ar',
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- 2. patients
create table patients (
  user_id               uuid primary key references users(id) on delete cascade,
  full_name             text not null,
  date_of_birth         date,
  diagnosis_date        date,
  insulin_method        text check (insulin_method in ('pens', 'syringes', 'pump')),
  glucose_meter_type    text check (glucose_meter_type in ('fingerstick', 'cgm', 'both')),
  preferred_unit        glucose_unit not null default 'mg/dL',
  managed_by_caregiver  boolean not null default false,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now()
);

-- 3. physicians
create table physicians (
  user_id     uuid primary key references users(id) on delete cascade,
  full_name   text not null,
  specialty   text,
  workplace   text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- 4. care_links – the physician's care plan for one patient (FR-02, FR-03, FR-04)
create table care_links (
  id                 uuid primary key default gen_random_uuid(),
  patient_id         uuid references patients(user_id) on delete cascade,   -- null until the patient joins
  physician_id       uuid not null references physicians(user_id) on delete cascade,
  patient_name       text not null,                                         -- name typed by the physician
  status             link_status not null default 'pending',
  care_start         date not null default current_date,
  care_end           date,                                                  -- null = open-ended
  delivery_mode      delivery_mode not null default 'realtime',
  delivery_time      time,                                                  -- daily / weekdays / weekly
  delivery_weekdays  int[] check (delivery_weekdays <@ array[0,1,2,3,4,5,6]), -- 0 = Monday
  critical_bypass    boolean not null default true,
  price_amount       numeric(10,2) check (price_amount >= 0),
  price_currency     text check (price_currency in ('ILS', 'JOD', 'USD')),
  price_period       price_period,
  price_accepted_at  timestamptz,
  last_delivered_at  timestamptz,
  consent_id         uuid,
  ended_by           text check (ended_by in ('physician', 'expiry', 'patient')),
  linked_at          timestamptz,
  ended_at           timestamptz,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  check (care_end is null or care_end >= care_start),
  check (delivery_mode = 'realtime' or delivery_time is not null),
  check (delivery_mode not in ('weekdays', 'weekly') or cardinality(delivery_weekdays) >= 1)
);
-- one active care period per patient (FR-LINK-002)
create unique index care_links_one_active_per_patient on care_links(patient_id) where status = 'active';

-- 5. invite_codes – one-time registration codes (FR-02, FR-LINK-001)
create table invite_codes (
  code          text primary key check (char_length(code) = 8),
  physician_id  uuid not null references physicians(user_id) on delete cascade,
  link_id       uuid not null references care_links(id) on delete cascade,
  expires_at    timestamptz not null default now() + interval '7 days',
  used_by       uuid references patients(user_id),
  used_at       timestamptz,
  created_at    timestamptz not null default now()
);

-- 6. glucose_readings – the main entry of each log (FR-05, FR-06, FR-10)
create table glucose_readings (
  id                 uuid primary key default gen_random_uuid(),
  patient_id         uuid not null references patients(user_id) on delete cascade,
  value_mgdl         numeric(6,1) check (value_mgdl between 1 and 1500),
  range_flag         range_flag not null default 'none',
  original_unit      glucose_unit not null default 'mg/dL',
  context            reading_context not null,
  source             entry_source not null,
  confirmed          boolean not null default true,
  extreme_confirmed  boolean not null default false,
  measured_at        timestamptz not null,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  -- a value is required unless the meter showed HI / LO
  check ((range_flag = 'none') = (value_mgdl is not null)),
  -- values above 600 or below 40 must be confirmed by the patient
  check (value_mgdl is null or value_mgdl between 40 and 600 or extreme_confirmed)
);
create index glucose_readings_patient_time on glucose_readings(patient_id, measured_at desc);

-- 7. food_items – Palestinian food carbohydrate table (FR-07)
create table food_items (
  id                   uuid primary key default gen_random_uuid(),
  name_ar              text not null,
  name_en              text not null,
  standard_portion     text not null,
  carbs_g_per_portion  numeric(6,1) not null check (carbs_g_per_portion >= 0),
  reference_source     text,
  reviewed_by          text,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now()
);

-- 8. meals – meals eaten before a reading (FR-07)
create table meals (
  id            uuid primary key default gen_random_uuid(),
  patient_id    uuid not null references patients(user_id) on delete cascade,
  reading_id    uuid not null references glucose_readings(id) on delete cascade,
  food_item_id  uuid references food_items(id),
  description   text not null,
  portion       text,
  carbs_g       numeric(6,1) check (carbs_g between 0 and 400),
  carbs_basis   text not null default 'manual' check (carbs_basis in ('table', 'manual')),
  source        entry_source not null,
  eaten_at      timestamptz not null,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

-- 9. insulin_doses – optional, before the reading (FR-08)
create table insulin_doses (
  id          uuid primary key default gen_random_uuid(),
  patient_id  uuid not null references patients(user_id) on delete cascade,
  reading_id  uuid references glucose_readings(id) on delete cascade,
  kind        insulin_kind not null,
  units       numeric(5,1) not null check (units between 0.5 and 100),
  source      entry_source not null,
  taken_at    timestamptz not null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- 10. activities – optional exercise before the reading (FR-08)
create table activities (
  id            uuid primary key default gen_random_uuid(),
  patient_id    uuid not null references patients(user_id) on delete cascade,
  reading_id    uuid references glucose_readings(id) on delete cascade,
  type          text not null,
  duration_min  int not null check (duration_min between 1 and 600),
  intensity     intensity,
  source        entry_source not null,
  started_at    timestamptz not null,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

-- 11. notes – optional notes, including medical notes (FR-08)
create table notes (
  id          uuid primary key default gen_random_uuid(),
  patient_id  uuid not null references patients(user_id) on delete cascade,
  reading_id  uuid references glucose_readings(id) on delete cascade,
  text        text not null check (char_length(text) between 1 and 2000),
  is_medical  boolean not null default false,
  source      entry_source not null,
  noted_at    timestamptz not null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- 12. therapy_settings – versioned ICR / ISF, written only on physician approval (FR-20, FR-21)
create table therapy_settings (
  id              uuid primary key default gen_random_uuid(),
  patient_id      uuid not null references patients(user_id) on delete cascade,
  icr             numeric(5,1) check (icr > 0),
  isf             numeric(5,1) check (isf > 0),
  version         int not null,
  approved_by     uuid not null references physicians(user_id),
  suggestion_id   uuid,
  effective_from  timestamptz not null default now(),
  created_at      timestamptz not null default now(),
  unique (patient_id, version)
);

-- 13. alert_thresholds – versioned limits set by the physician (FR-12)
create table alert_thresholds (
  id              uuid primary key default gen_random_uuid(),
  patient_id      uuid not null references patients(user_id) on delete cascade,
  critical_low    numeric(6,1) not null,
  low             numeric(6,1) not null,
  high            numeric(6,1) not null,
  critical_high   numeric(6,1) not null,
  post_meal_high  numeric(6,1),
  cv_limit        numeric(5,1),
  version         int not null,
  set_by          uuid not null references physicians(user_id),
  set_at          timestamptz not null default now(),
  unique (patient_id, version),
  check (critical_low < low and low < high and high < critical_high)
);

-- 14. instruction_rules – physician rules shown to the patient as pop-ups (FR-13)
create table instruction_rules (
  id            uuid primary key default gen_random_uuid(),
  rule_group    uuid not null default gen_random_uuid(),   -- same group across versions of one rule
  patient_id    uuid not null references patients(user_id) on delete cascade,
  physician_id  uuid not null references physicians(user_id),
  condition     rule_condition not null,
  value_mgdl    numeric(6,1) not null check (value_mgdl between 1 and 1500),
  context       reading_context,                           -- null = any context
  message       text not null check (char_length(message) between 1 and 300),
  active        boolean not null default true,
  deleted       boolean not null default false,             -- removed by the physician (history kept)
  version       int not null default 1,
  set_at        timestamptz not null default now(),
  unique (rule_group, version)
);

-- 15. alerts (FR-10, FR-12, FR-14, FR-15)
create table alerts (
  id          uuid primary key default gen_random_uuid(),
  patient_id  uuid not null references patients(user_id) on delete cascade,
  reading_id  uuid references glucose_readings(id) on delete cascade,
  type        alert_type not null,
  severity    alert_severity not null,
  evidence    jsonb not null default '{}'::jsonb,
  status      alert_status not null default 'open',
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- 16. suggestions – ICR/ISF proposals, never visible to patients (FR-19, FR-20)
create table suggestions (
  id              uuid primary key default gen_random_uuid(),
  patient_id      uuid not null references patients(user_id) on delete cascade,
  parameter       therapy_param not null,
  current_value   numeric(5,1),
  proposed_value  numeric(5,1) not null,
  approved_value  numeric(5,1),
  evidence        jsonb not null default '{}'::jsonb,
  status          suggestion_status not null default 'pending_approval',
  reviewed_by     uuid references physicians(user_id),
  reviewed_at     timestamptz,
  note            text,                                    -- optional note on rejection
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);
-- at most one pending suggestion per parameter per patient (FR-SUG-001)
create unique index suggestions_one_pending on suggestions(patient_id, parameter) where status = 'pending_approval';
alter table therapy_settings add constraint therapy_settings_suggestion_fk foreign key (suggestion_id) references suggestions(id);

-- 17. reports – cached anomaly reports (FR-17, FR-18)
create table reports (
  id            uuid primary key default gen_random_uuid(),
  patient_id    uuid not null references patients(user_id) on delete cascade,
  period_from   date not null,
  period_to     date not null,
  language      ui_language not null default 'en',
  rows          jsonb not null default '[]'::jsonb,
  summary       text,
  generated_at  timestamptz not null default now()
);

-- 18. notifications (FR-22)
create table notifications (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references users(id) on delete cascade,
  type        text not null,
  payload     jsonb not null default '{}'::jsonb,
  read_at     timestamptz,
  created_at  timestamptz not null default now()
);

-- 19. consents (FR-24)
create table consents (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references users(id) on delete cascade,
  type          consent_type not null,
  text_version  text not null,
  given_at      timestamptz not null default now(),
  withdrawn_at  timestamptz
);
alter table care_links add constraint care_links_consent_fk foreign key (consent_id) references consents(id);

-- 20. audit_log – append-only (FR-23)
create table audit_log (
  id         bigint generated always as identity primary key,
  actor_id   uuid,
  action     text not null,
  entity     text not null,
  entity_id  text,
  details    jsonb not null default '{}'::jsonb,
  at         timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Helper functions used by row-level security
-- ---------------------------------------------------------------------------
create or replace function current_role_of_user() returns user_role
language sql stable security definer set search_path = public as $$
  select role from users where id = auth.uid()
$$;

-- true when the signed-in physician supervises the patient in an active care period (FR-04)
create or replace function is_supervising_physician(p_patient uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from care_links
    where patient_id = p_patient
      and physician_id = auth.uid()
      and status = 'active'
      and (care_end is null or care_end >= current_date)
  )
$$;

-- true when the physician supervised the patient at any time (read-only access to old data, FR-LINK-004)
create or replace function has_supervised(p_patient uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from care_links
    where patient_id = p_patient and physician_id = auth.uid() and status in ('active', 'ended')
  )
$$;

-- ---------------------------------------------------------------------------
-- Row-level security
-- The FastAPI backend also checks every request (defence in depth, NFR-06).
-- ---------------------------------------------------------------------------
alter table users              enable row level security;
alter table patients           enable row level security;
alter table physicians         enable row level security;
alter table care_links         enable row level security;
alter table invite_codes       enable row level security;
alter table glucose_readings   enable row level security;
alter table food_items         enable row level security;
alter table meals              enable row level security;
alter table insulin_doses      enable row level security;
alter table activities         enable row level security;
alter table notes              enable row level security;
alter table therapy_settings   enable row level security;
alter table alert_thresholds   enable row level security;
alter table instruction_rules  enable row level security;
alter table alerts             enable row level security;
alter table suggestions        enable row level security;
alter table reports            enable row level security;
alter table notifications      enable row level security;
alter table consents           enable row level security;
alter table audit_log          enable row level security;

-- users: everyone sees and edits only their own profile row
create policy users_self_select on users for select to authenticated using (id = auth.uid());
create policy users_self_insert on users for insert to authenticated with check (id = auth.uid());
create policy users_self_update on users for update to authenticated using (id = auth.uid());

-- patients: own row; supervising (or former) physician can read
create policy patients_self on patients for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy patients_physician_read on patients for select to authenticated using (has_supervised(user_id));

-- physicians: own row; a linked patient can read their physician's name
create policy physicians_self on physicians for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy physicians_patient_read on physicians for select to authenticated using (
  exists (select 1 from care_links l where l.physician_id = physicians.user_id and l.patient_id = auth.uid()));

-- care_links: physician manages own links; patient reads own link
create policy care_links_physician on care_links for all to authenticated using (physician_id = auth.uid()) with check (physician_id = auth.uid());
create policy care_links_patient_read on care_links for select to authenticated using (patient_id = auth.uid());

-- invite_codes: physician only (patients redeem through the backend)
create policy invite_codes_physician on invite_codes for all to authenticated using (physician_id = auth.uid()) with check (physician_id = auth.uid());

-- clinical entries: patient owns them; supervising physician reads (delivery schedule is applied by the API)
create policy readings_self on glucose_readings for all to authenticated using (patient_id = auth.uid()) with check (patient_id = auth.uid());
create policy readings_physician_read on glucose_readings for select to authenticated using (has_supervised(patient_id));
create policy meals_self on meals for all to authenticated using (patient_id = auth.uid()) with check (patient_id = auth.uid());
create policy meals_physician_read on meals for select to authenticated using (has_supervised(patient_id));
create policy insulin_self on insulin_doses for all to authenticated using (patient_id = auth.uid()) with check (patient_id = auth.uid());
create policy insulin_physician_read on insulin_doses for select to authenticated using (has_supervised(patient_id));
create policy activities_self on activities for all to authenticated using (patient_id = auth.uid()) with check (patient_id = auth.uid());
create policy activities_physician_read on activities for select to authenticated using (has_supervised(patient_id));
create policy notes_self on notes for all to authenticated using (patient_id = auth.uid()) with check (patient_id = auth.uid());
create policy notes_physician_read on notes for select to authenticated using (has_supervised(patient_id));

-- food table: readable by every signed-in user; maintained by the team (service role)
create policy food_items_read on food_items for select to authenticated using (true);

-- therapy settings: patient reads approved values; only the supervising physician writes (FR-20, FR-21)
create policy therapy_patient_read on therapy_settings for select to authenticated using (patient_id = auth.uid());
create policy therapy_physician_read on therapy_settings for select to authenticated using (has_supervised(patient_id));
create policy therapy_physician_insert on therapy_settings for insert to authenticated
  with check (is_supervising_physician(patient_id) and approved_by = auth.uid());

-- limits and instruction rules: supervising physician writes; patient reads own (FR-12, FR-13)
create policy thresholds_physician on alert_thresholds for all to authenticated
  using (is_supervising_physician(patient_id)) with check (is_supervising_physician(patient_id) and set_by = auth.uid());
create policy thresholds_patient_read on alert_thresholds for select to authenticated using (patient_id = auth.uid());
create policy rules_physician on instruction_rules for all to authenticated
  using (is_supervising_physician(patient_id)) with check (is_supervising_physician(patient_id) and physician_id = auth.uid());
create policy rules_patient_read on instruction_rules for select to authenticated using (patient_id = auth.uid() and active and not deleted);

-- alerts: patient reads own; supervising physician reads and marks reviewed
create policy alerts_patient_read on alerts for select to authenticated using (patient_id = auth.uid());
create policy alerts_physician_read on alerts for select to authenticated using (has_supervised(patient_id));
create policy alerts_physician_update on alerts for update to authenticated using (is_supervising_physician(patient_id));

-- suggestions: physicians only – there is deliberately NO patient policy (BR-02, NFR-08)
create policy suggestions_physician_read on suggestions for select to authenticated using (has_supervised(patient_id));
create policy suggestions_physician_update on suggestions for update to authenticated using (is_supervising_physician(patient_id));

-- reports: physicians only
create policy reports_physician on reports for select to authenticated using (has_supervised(patient_id));

-- notifications and consents: own rows
create policy notifications_self on notifications for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy consents_self on consents for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- audit_log: no policies for app users → no read, update or delete from the apps (FR-23).
-- The backend writes it with the service role.
revoke update, delete on audit_log from authenticated, anon;
