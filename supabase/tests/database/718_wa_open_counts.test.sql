-- WhatsApp opens in numbers (D386).
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'), ('b0000000-0000-4000-8000-00000000000b', 'babul@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'other@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'), ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'counsellor'),
    ('22222222-2222-4222-8222-222222222222', 'c0000000-0000-4000-8000-00000000000c', 'admin');
insert into public.session_context (session_id, user_id, institution_id)
select ('5e550000-0000-4000-8000-00000000000' || right(user_id::text, 1))::uuid, user_id, institution_id from public.memberships;
insert into public.leads (id, institution_id, name, phone, assigned_to) values
    ('1ead0000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Rahim', '01300000001', 'b0000000-0000-4000-8000-00000000000b'),
    ('1ead0000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'Karim', '01300000002', 'b0000000-0000-4000-8000-00000000000b');
insert into public.message_templates (id, institution_id, name, body, is_shared, owner_id) values
    ('7e000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Fees', 'Hello', true, null);
-- Babul opened Rahim's three times and Karim's once; Asha once. Rahim wrote back after the second open.
insert into public.wa_opens (institution_id, user_id, lead_id, source, template_id, with_text, opened_at, away_sec, result, client_id) values
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', '1ead0000-0000-4000-8000-000000000001', 'lead_page', null, false, now() - interval '3 minutes', 5, 'sent', 'client-01'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', '1ead0000-0000-4000-8000-000000000001', 'template', '7e000000-0000-4000-8000-000000000001', true, now() - interval '2 minutes', 30, 'unknown', 'client-02'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', '1ead0000-0000-4000-8000-000000000001', 'lead_page', null, false, now(), null, 'called', 'client-03'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', '1ead0000-0000-4000-8000-000000000002', 'lead_list', null, false, now() - interval '20 days', 3, 'unknown', 'client-04'),
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', '1ead0000-0000-4000-8000-000000000002', 'board', null, false, now(), 3, 'nothing', 'client-05');
insert into public.call_logs (institution_id, lead_id, user_id, channel, media, direction, outcome, called_at) values
    ('11111111-1111-4111-8111-111111111111', '1ead0000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-00000000000b', 'whatsapp', 'message', 'incoming', 'message', now() - interval '1 minute');

create function pg_temp.as_user(p text) returns text language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
-- the last 30 days, so a test at midnight counts the same
create function pg_temp.rep(p_user uuid default null) returns jsonb language sql as $$
    select public.wa_opens_report(current_date - 30, current_date + 1, p_user) $$;
set local role authenticated;

select pg_temp.as_user('a');
select is(pg_temp.rep() -> 'total', '{"opens": 5, "sent": 1, "called": 1, "estimated": 1, "unknown": 2, "replied": 1}'::jsonb, 'An admin sees everybody''s opens added up');
select is(pg_temp.rep() #>> '{people,0,key}', 'b0000000-0000-4000-8000-00000000000b', 'the busiest person first');
select is((select sum((x ->> 'opens')::int)::int from jsonb_array_elements(pg_temp.rep() -> 'people') x), 5, 'the people add up to the total');
select is((select sum((x ->> 'opens')::int)::int from jsonb_array_elements(pg_temp.rep() -> 'days') x), 5, 'so do the days');
select is((select string_agg((x ->> 'key') || ' ' || (x ->> 'opens'), ', ' order by x ->> 'key') from jsonb_array_elements(pg_temp.rep() -> 'sources') x),
    'board 1, lead_list 1, lead_page 2, template 1', 'and the places');
select is(jsonb_array_length(pg_temp.rep() -> 'templates'), 1, 'only opens with a template are under templates');
select is(pg_temp.rep() #>> '{templates,0,replied}', '1', 'The reply goes to the last open before it, the one with the template');
select is(pg_temp.rep('a0000000-0000-4000-8000-00000000000a') #>> '{total,opens}', '1', 'One person');

select pg_temp.as_user('b');
select is(pg_temp.rep() #>> '{total,opens}', '4', 'A caller sees only the own opens');
select throws_ok($$select pg_temp.rep('a0000000-0000-4000-8000-00000000000a')$$, '42501', null, 'and cannot ask for a colleague''s');
select is(jsonb_array_length(public.my_wa_today() -> 'unsure'), 1, 'Home lists the not-sure opens of the last 7 days');
select is(public.my_wa_today() #>> '{unsure,0,lead}', 'Rahim', 'with the lead');
select ok((public.my_wa_today() #>> '{total,opens}')::int between 1 and 3, 'and counts today only');
select throws_ok($$select public.wa_opens_report(current_date, current_date - 1)$$, '22023', null, 'The dates must be in order');

select pg_temp.as_user('c');
select is(pg_temp.rep(), '{"total": {"opens": 0, "sent": 0, "called": 0, "estimated": 0, "unknown": 0, "replied": 0}, "people": [], "days": [], "sources": [], "templates": []}'::jsonb,
    'Another institution sees nothing');
reset role;
select ok(not has_function_privilege('anon', 'public.wa_opens_report(date, date, uuid)', 'execute'), 'Not for visitors');
select * from finish();
rollback;
