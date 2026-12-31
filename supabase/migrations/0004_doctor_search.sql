-- Patients search for a physician and send a request; the physician accepts it with a care plan, or declines.
-- Run after 0003_meal_name.sql.
create table physician_listings (
  physician_id  uuid primary key references physicians(user_id) on delete cascade,
  specialty     text not null check (specialty in ('endocrinology', 'internal', 'pediatric', 'family', 'other')),
  governorate   text not null check (governorate in ('jenin', 'tubas', 'tulkarm', 'nablus', 'qalqilya', 'salfit', 'ramallah', 'jericho',
                  'jerusalem', 'bethlehem', 'hebron', 'north_gaza', 'gaza', 'deir_al_balah', 'khan_yunis', 'rafah')),
  workplace     text not null check (char_length(workplace) between 1 and 200),
  about         text check (char_length(about) between 1 and 300),
  listed        boolean not null default true,   -- the physician's own choice
  approved_at   timestamptz,                     -- set by the team (backend/approve_physician.py) after checking who it is
  updated_at    timestamptz not null default now()
);

create table care_requests (
  id            uuid primary key default gen_random_uuid(),
  patient_id    uuid not null references patients(user_id) on delete cascade,
  physician_id  uuid not null references physicians(user_id) on delete cascade,
  message       text check (char_length(message) between 1 and 300),
  status        text not null default 'waiting' check (status in ('waiting', 'accepted', 'joined', 'declined', 'cancelled', 'expired')),
  code          text unique references invite_codes(code) on delete set null,  -- of the care plan offered when accepting
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create unique index care_requests_one_open on care_requests(patient_id) where status in ('waiting', 'accepted');
create index care_requests_physician on care_requests(physician_id) where status = 'waiting';

-- There are deliberately NO policies: only the backend reads and writes these tables.
-- With a policy of their own, physicians could approve themselves.
alter table physician_listings enable row level security;
alter table care_requests enable row level security;
