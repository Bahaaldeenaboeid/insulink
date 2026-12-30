-- Row-level security tests (NFR-06, NFR-08, FR-04). Run after auth_stub.sql and the migration.
-- Each check raises an exception if it fails, so the script stops at the first failure.
\set ON_ERROR_STOP on
set client_min_messages = warning;

-- Test data: physician A with patient X (active), physician B with patient Y (active)
insert into auth.users values
  ('00000000-0000-0000-0000-0000000000a1', 'drA@test'), ('00000000-0000-0000-0000-0000000000b1', 'drB@test'),
  ('00000000-0000-0000-0000-0000000000c1', 'x@test'),   ('00000000-0000-0000-0000-0000000000d1', 'y@test');
insert into users (id, email, role) values
  ('00000000-0000-0000-0000-0000000000a1', 'drA@test', 'physician'), ('00000000-0000-0000-0000-0000000000b1', 'drB@test', 'physician'),
  ('00000000-0000-0000-0000-0000000000c1', 'x@test', 'patient'),     ('00000000-0000-0000-0000-0000000000d1', 'y@test', 'patient');
insert into physicians (user_id, full_name) values
  ('00000000-0000-0000-0000-0000000000a1', 'Dr A'), ('00000000-0000-0000-0000-0000000000b1', 'Dr B');
insert into patients (user_id, full_name) values
  ('00000000-0000-0000-0000-0000000000c1', 'Patient X'), ('00000000-0000-0000-0000-0000000000d1', 'Patient Y');
insert into care_links (patient_id, physician_id, patient_name, status, linked_at) values
  ('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a1', 'Patient X', 'active', now()),
  ('00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000b1', 'Patient Y', 'active', now());
insert into glucose_readings (patient_id, value_mgdl, context, source, measured_at) values
  ('00000000-0000-0000-0000-0000000000c1', 120, 'fasting', 'text', now()),
  ('00000000-0000-0000-0000-0000000000d1', 180, 'post_meal', 'voice', now());
insert into suggestions (patient_id, parameter, current_value, proposed_value) values
  ('00000000-0000-0000-0000-0000000000c1', 'icr', 10, 9);
insert into advice (patient_id, physician_id, category, draft, message, status, decided_at) values
  ('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a1', 'food', 'draft words', null, 'draft', null),
  ('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a1', 'food', 'draft words', 'approved words', 'approved', now());

insert into physician_listings (physician_id, specialty, governorate, workplace) values
  ('00000000-0000-0000-0000-0000000000a1', 'endocrinology', 'bethlehem', 'Clinic A');
insert into care_requests (patient_id, physician_id) values
  ('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a1');

create or replace function pg_temp.expect(label text, ok boolean) returns void language plpgsql as $$
begin
  if not ok then raise exception 'FAILED: %', label; end if;
  raise notice 'ok: %', label;
end $$;

-- ---- as physician A
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);
select pg_temp.expect('physician A sees patient X readings', (select count(*) from glucose_readings where patient_id = '00000000-0000-0000-0000-0000000000c1') = 1);
select pg_temp.expect('physician A sees 0 readings of patient Y', (select count(*) from glucose_readings where patient_id = '00000000-0000-0000-0000-0000000000d1') = 0);
select pg_temp.expect('physician A sees only own patient', (select count(*) from patients) = 1);
select pg_temp.expect('physician A sees suggestion of X', (select count(*) from suggestions) = 1);
select pg_temp.expect('physician A sees advice of X', (select count(*) from advice) = 2);
select pg_temp.expect('audit log not readable', (select count(*) from audit_log) = 0);

-- a physician cannot approve themselves
update physician_listings set approved_at = now();
do $$ begin
  insert into physician_listings (physician_id, specialty, governorate, workplace, approved_at)
    values ('00000000-0000-0000-0000-0000000000a1', 'other', 'gaza', 'x', now());
  raise exception 'FAILED: physician could approve themselves';
exception when insufficient_privilege then raise notice 'ok: physician cannot approve themselves';
end $$;
select pg_temp.expect('requests are read only through the backend', (select count(*) from care_requests) = 0);

-- ---- as patient X
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c1', false);
select pg_temp.expect('patient X sees only own readings', (select count(*) from glucose_readings) = 1);
select pg_temp.expect('patient X never sees suggestions (NFR-08)', (select count(*) from suggestions) = 0);
select pg_temp.expect('patient X never reads advice rows directly: they hold the draft', (select count(*) from advice) = 0);
select pg_temp.expect('patient X sees own physician', (select count(*) from physicians) = 1);

-- patient X cannot write therapy settings or rules
do $$ begin
  insert into therapy_settings (patient_id, icr, version, approved_by)
    values ('00000000-0000-0000-0000-0000000000c1', 8, 1, '00000000-0000-0000-0000-0000000000a1');
  raise exception 'FAILED: patient could write therapy settings';
exception when insufficient_privilege then raise notice 'ok: patient cannot write therapy settings';
end $$;

-- ---- physician B cannot set limits for patient X
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000b1', false);
select pg_temp.expect('physician B sees no advice of patient X', (select count(*) from advice) = 0);
do $$ begin
  insert into alert_thresholds (patient_id, critical_low, low, high, critical_high, version, set_by)
    values ('00000000-0000-0000-0000-0000000000c1', 54, 70, 180, 250, 1, '00000000-0000-0000-0000-0000000000b1');
  raise exception 'FAILED: physician B could set limits for patient X';
exception when insufficient_privilege then raise notice 'ok: other physician cannot set limits';
end $$;

-- ---- after the care period ends, physician A keeps read-only access but cannot write (FR-LINK-004)
reset role;
update care_links set status = 'ended', ended_at = now(), ended_by = 'physician' where physician_id = '00000000-0000-0000-0000-0000000000a1';
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);
select pg_temp.expect('ended link: old readings still readable', (select count(*) from glucose_readings) = 1);
do $$ begin
  insert into instruction_rules (patient_id, physician_id, condition, value_mgdl, message)
    values ('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a1', 'above', 250, 'test');
  raise exception 'FAILED: ended physician could add a rule';
exception when insufficient_privilege then raise notice 'ok: ended physician cannot add rules';
end $$;

-- ---- data checks
reset role;
select pg_temp.expect('listing still not approved', (select approved_at is null from physician_listings));
do $$ begin
  insert into glucose_readings (patient_id, value_mgdl, context, source, measured_at)
    values ('00000000-0000-0000-0000-0000000000c1', 650, 'other', 'text', now());
  raise exception 'FAILED: 650 saved without confirmation';
exception when check_violation then raise notice 'ok: value above 600 needs confirmation';
end $$;
insert into glucose_readings (patient_id, value_mgdl, context, source, measured_at, extreme_confirmed)
  values ('00000000-0000-0000-0000-0000000000c1', 650, 'other', 'text', now(), true);
insert into glucose_readings (patient_id, value_mgdl, range_flag, context, source, measured_at)
  values ('00000000-0000-0000-0000-0000000000c1', null, 'above_range', 'other', 'photo', now());
do $$ begin
  insert into glucose_readings (patient_id, value_mgdl, context, source, measured_at, extreme_confirmed)
    values ('00000000-0000-0000-0000-0000000000c1', 2000, 'other', 'text', now(), true);
  raise exception 'FAILED: 2000 accepted';
exception when check_violation then raise notice 'ok: 2000 rejected as typing error';
end $$;
select 'ALL RLS AND DATA TESTS PASSED' as result;
