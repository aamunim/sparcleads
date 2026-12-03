-- The WhatsApp calls screen and the WhatsApp report (spec §2.41 6.3, 6.7).
begin;
create extension if not exists pgtap with schema extensions;
select plan(11);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipa@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', '11111111-1111-4111-8111-111111111111');
update public.profiles set full_name = 'Kamal' where id = 'c0000000-0000-4000-8000-00000000000c';

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create function pg_temp.today() returns date language sql as $$ select (now() at time zone 'Asia/Dhaka')::date $$;
grant execute on function pg_temp.today() to authenticated;


select pg_temp.as_user('c');
set local role authenticated;
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01711000001"}'));
select public.log_call(pg_temp.s('l1'), 'message', 'Sent the fee list', null, null, 'outgoing', 'whatsapp', 'message');
select public.log_call(pg_temp.s('l1'), 'connected', null, 120, null, 'outgoing', 'whatsapp', 'voice');
select public.log_call(pg_temp.s('l1'), 'missed', null, null, null, 'missed', 'whatsapp', 'video');
select public.log_call(pg_temp.s('l1'), 'connected', null, 60, null, 'outgoing', 'phone');
select pg_temp.as_user('d');
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01711000002"}'));
select public.log_call(pg_temp.s('l2'), 'message', null, null, null, 'incoming', 'whatsapp', 'message');

-- Kamal sees his lead's WhatsApp entries only (not the phone call, not Dipa's lead)
select pg_temp.as_user('c');
select is(jsonb_array_length(public.whatsapp_log(pg_temp.today(), pg_temp.today()) -> 'rows'), 3, 'three WhatsApp rows');
select is(public.whatsapp_log(pg_temp.today(), pg_temp.today()) -> 'summary', '{"calls": 2, "connected": 1, "messages": 1}'::jsonb, 'summary');
select is(jsonb_array_length(public.whatsapp_log(pg_temp.today(), pg_temp.today(), 'messages') -> 'rows'), 1, 'messages only');
select is(jsonb_array_length(public.whatsapp_log(pg_temp.today(), pg_temp.today(), 'calls') -> 'rows'), 2, 'calls only');
select is((public.whatsapp_log(pg_temp.today(), pg_temp.today()) -> 'rows' -> 0 ->> 'can_delete'), 'true', 'own hand-written row can be deleted');
select is(jsonb_array_length(public.whatsapp_log(pg_temp.today() - 3, pg_temp.today() - 1) -> 'rows'), 0, 'another period');

-- the report: Kamal sees himself
select is(public.whatsapp_report(pg_temp.today(), pg_temp.today()) -> 'totals' ->> 'calls', '2', 'his calls');
select is(public.whatsapp_report(pg_temp.today(), pg_temp.today()) -> 'totals' ->> 'talk_sec', '120', 'talk time of connected calls');
select throws_ok($$select public.whatsapp_report(pg_temp.today(), pg_temp.today(), 'd0000000-0000-4000-8000-00000000000d')$$, '42501',
    'You can see only your own report.', 'not someone else''s');

-- the admin sees everyone
select pg_temp.as_user('a');
select is(public.whatsapp_report(pg_temp.today(), pg_temp.today()) -> 'totals' ->> 'messages_received', '1', 'Dipa''s incoming message counts');
select is(jsonb_array_length(public.whatsapp_report(pg_temp.today(), pg_temp.today()) -> 'people'), 2, 'one line per person');

select * from finish();
rollback;
