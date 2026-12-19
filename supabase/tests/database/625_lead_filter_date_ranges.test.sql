-- Leads part চ (D239): custom date ranges in leads_list, and day_range.
begin;
create extension if not exists pgtap with schema extensions;
select plan(12);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');

-- Anis added 10 days ago with a call due in 3 days; Bina added today, visit planned in 2 days
insert into public.leads (id, institution_id, name, phone, stage_id, created_at, next_follow_up_at)
select v.id::uuid, '11111111-1111-4111-8111-111111111111', v.name, v.phone, s.id, v.added, v.nc
from (values
    ('1e000000-0000-4000-8000-000000000001', 'Anis', '01300006251', now() - interval '10 days', now() + interval '3 days'),
    ('1e000000-0000-4000-8000-000000000002', 'Bina', '01300006252', now(), null::timestamptz)) v(id, name, phone, added, nc)
join public.pipeline_stages s on s.institution_id = '11111111-1111-4111-8111-111111111111' and s.key = 'new';
set local session_replication_role = replica;
update public.leads set created_at = now() - interval '10 days' where id = '1e000000-0000-4000-8000-000000000001';
set local session_replication_role = origin;
insert into public.lead_visits (institution_id, lead_id, status, planned_at) values
    ('11111111-1111-4111-8111-111111111111', '1e000000-0000-4000-8000-000000000002', 'planned', now() + interval '2 days');

select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;

create function pg_temp.names(p jsonb) returns text language sql as $$
    select coalesce(string_agg(r ->> 'name', ', ' order by r ->> 'name'), '') from jsonb_array_elements(public.leads_list(p) -> 'rows') r
$$;
create function pg_temp.d(n integer) returns text language sql as $$
    select to_char((now() at time zone 'Asia/Dhaka')::date + n, 'YYYY-MM-DD')
$$;

select is(public.day_range('{"from": "2026-03-10", "to": "2026-03-12"}'), '[2026-03-10,2026-03-13)'::daterange, 'both ends counted');
select is(public.day_range('{"to": "2026-03-10"}'), '[2026-03-10,2026-03-11)'::daterange, 'a missing side copies the other');
select is(public.day_range('{"from": "2026-03-12", "to": "2026-03-10"}'), '[2026-03-10,2026-03-13)'::daterange, 'reversed days are swapped');
select is(public.day_range('{"from": "2026-02-31"}'), null, 'an impossible day is no range');
select is(public.day_range('"7d"'), null, 'a string is no range');

select is(pg_temp.names(jsonb_build_object('added', jsonb_build_object('from', pg_temp.d(-11), 'to', pg_temp.d(-9)))), 'Anis', 'added between');
select is(pg_temp.names(jsonb_build_object('added', jsonb_build_object('from', pg_temp.d(0)))), 'Bina', 'added on one day');
select is(pg_temp.names('{"added": {"from": "someday"}}'), 'Anis, Bina', 'a broken range is no filter');
select is(pg_temp.names(jsonb_build_object('next_call', jsonb_build_object('from', pg_temp.d(1), 'to', pg_temp.d(5)))), 'Anis',
    'next call between, future days allowed');
select is(pg_temp.names(jsonb_build_object('visit', jsonb_build_object('from', pg_temp.d(2)))), 'Bina', 'visit planned for that day');
select is(pg_temp.names(jsonb_build_object('visit', jsonb_build_object('from', pg_temp.d(3), 'to', pg_temp.d(9)))), '', 'not on other days');
select is(pg_temp.names(jsonb_build_object('activity', jsonb_build_object('kind', 'stage', 'not', true, 'when', 'custom',
    'from_day', pg_temp.d(-1), 'to_day', pg_temp.d(0)))), 'Anis, Bina', 'activity with custom days: no stage moved in them');

select * from finish();
rollback;
