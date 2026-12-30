-- Lifestyle advice: drafted by AI, sent to the patient only after the physician approves it.
-- Run after 0001_init.sql.
create table advice (
  id            uuid primary key default gen_random_uuid(),
  patient_id    uuid not null references patients(user_id) on delete cascade,
  physician_id  uuid not null references physicians(user_id) on delete cascade,
  category      text not null check (category in ('food', 'exercise', 'routine')),
  draft         text not null check (char_length(draft) between 1 and 300),   -- the AI's words, never changed
  message       text check (char_length(message) between 1 and 300),          -- the words the physician approved
  evidence      jsonb not null default '[]'::jsonb,
  status        text not null default 'draft' check (status in ('draft', 'approved', 'rejected', 'withdrawn', 'superseded')),
  created_at    timestamptz not null default now(),
  decided_at    timestamptz,
  check (status not in ('approved', 'withdrawn') or (message is not null and decided_at is not null))
);
create index advice_patient on advice(patient_id, created_at desc);

-- There is deliberately NO patient policy: the row also holds the draft. The API sends patients only approved messages.
alter table advice enable row level security;
create policy advice_physician_read on advice for select to authenticated
  using (physician_id = auth.uid() and has_supervised(patient_id));
