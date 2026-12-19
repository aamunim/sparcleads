-- Leads part ঙ (D238): the ⚡ Activity filter and the Fee / payment filter of leads_list.
begin;
create extension if not exists pgtap with schema extensions;
select plan(17);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'babu@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'admin');
update public.profiles set full_name = 'Babu' where id = 'b0000000-0000-4000-8000-00000000000b';
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');

insert into public.leads (id, institution_id, name, phone, stage_id)
select v.id::uuid, '11111111-1111-4111-8111-111111111111', v.name, v.phone, s.id
from (values
    ('1e000000-0000-4000-8000-000000000001', 'Anis', '01300006241'),
    ('1e000000-0000-4000-8000-000000000002', 'Bina', '01300006242'),
    ('1e000000-0000-4000-8000-000000000003', 'Chaya', '01300006243')) v(id, name, phone)
join public.pipeline_stages s on s.institution_id = '11111111-1111-4111-8111-111111111111' and s.key = 'new';

-- Anis: 3 unanswered calls by Babu today. Bina: answered 2 days ago, then one unanswered; a note.
insert into public.call_logs (institution_id, lead_id, user_id, outcome, called_at) values
    ('11111111-1111-4111-8111-111111111111', '1e000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-00000000000b', 'no_answer', now() - interval '3 minutes'),
    ('11111111-1111-4111-8111-111111111111', '1e000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-00000000000b', 'no_answer', now() - interval '2 minutes'),
    ('11111111-1111-4111-8111-111111111111', '1e000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-00000000000b', 'no_answer', now() - interval '1 minute'),
    ('11111111-1111-4111-8111-111111111111', '1e000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-00000000000a', 'connected', now() - interval '2 days'),
    ('11111111-1111-4111-8111-111111111111', '1e000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-00000000000a', 'no_answer', now() - interval '1 minute');
insert into public.lead_activity (institution_id, lead_id, user_id, action, details) values
    ('11111111-1111-4111-8111-111111111111', '1e000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-00000000000a',
     'note_added', '{"text": "Father says the fee is high"}');
-- Chaya moves New → Contacted
update public.leads set stage_id = (select id from public.pipeline_stages
    where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'contacted')
where id = '1e000000-0000-4000-8000-000000000003';
update public.leads set fee_status = 'negotiating' where id = '1e000000-0000-4000-8000-000000000001';
update public.leads set fee_status = 'final', fee_final = 5000, fee_paid = 5000, fee_due = 0
where id = '1e000000-0000-4000-8000-000000000002';

select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;

create function pg_temp.names(p jsonb) returns text language sql as $$
    select coalesce(string_agg(r ->> 'name', ', ' order by r ->> 'name'), '') from jsonb_array_elements(public.leads_list(p) -> 'rows') r
$$;

select is(pg_temp.names('{"activity": {"kind": "call"}}'), 'Anis, Bina', 'call: leads we called in 30 days');
select is(pg_temp.names('{"activity": {"kind": "call", "outcome": "no_answer", "min": 3}}'), 'Anis',
    'no answer 3 times, counted since the last answered call');
select is(pg_temp.names('{"activity": {"kind": "call", "outcome": "no_answer", "min": 2}}'), 'Anis',
    'Bina''s answered call resets her count');
select is(pg_temp.names('{"activity": {"kind": "call", "outcome": "connected", "when": "today"}}'), '',
    'today: the answered call was 2 days ago');
select is(pg_temp.names('{"activity": {"kind": "call", "outcome": "connected", "when": "7d"}}'), 'Bina', '7 days finds it');
select is(pg_temp.names('{"activity": {"kind": "call", "not": true}}'), 'Chaya', 'not happened: never called');
select is(pg_temp.names('{"activity": {"kind": "call", "by": "b0000000-0000-4000-8000-00000000000b"}}'), 'Anis', 'by whom');
select is(pg_temp.names('{"activity": {"kind": "note", "words": "fee"}}'), 'Bina', 'note words');
select is(pg_temp.names('{"activity": {"kind": "note", "words": "hostel"}}'), '', 'other words find nothing');
select is(pg_temp.names(jsonb_build_object('activity', jsonb_build_object('kind', 'stage',
    'to', (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'contacted')))),
    'Chaya', 'stage moved to Contacted (the first stage at creation is not a move)');
select is((select r -> 'activity' from jsonb_array_elements(public.leads_list(
        '{"activity": {"kind": "call", "outcome": "no_answer"}}') -> 'rows') r where r ->> 'name' = 'Anis') - 'at',
    '{"n": 3, "by": "Babu", "info": "no_answer"}'::jsonb, 'each row says what the filter found');
select is((select r -> 'activity' from jsonb_array_elements(public.leads_list('{}') -> 'rows') r limit 1), 'null'::jsonb,
    'no activity line without the filter');
select is(pg_temp.names('{"activity": {"kind": "bogus"}}'), 'Anis, Bina, Chaya', 'an unknown kind is no filter');
select is(pg_temp.names('{"fee": "negotiating"}'), 'Anis', 'fee: negotiating');
select is(pg_temp.names('{"fee": "none"}'), 'Chaya', 'fee: no fee talk yet');
select is(pg_temp.names('{"fee": "paid"}'), 'Bina', 'fee: paid in full');

reset role;
select is((select array[x.lo, x.hi] from public.activity_window('{"when": "custom", "to_day": "2026-03-10"}', 'Asia/Dhaka') x),
    array['2026-03-10 00:00+06'::timestamptz, '2026-03-11 00:00+06'::timestamptz], 'a missing side copies the other');

select * from finish();
rollback;
