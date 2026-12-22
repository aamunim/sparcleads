-- Leads from Facebook Lead Ads (§2.36, D325). No call leaves the database.
begin;
create extension if not exists pgtap with schema extensions;
select plan(37);


insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bina@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipu@test.invalid');
insert into public.profiles (id, full_name) values
    ('a0000000-0000-4000-8000-00000000000a', 'Asha'), ('b0000000-0000-4000-8000-00000000000b', 'Bina'),
    ('c0000000-0000-4000-8000-00000000000c', 'Kamal'), ('d0000000-0000-4000-8000-00000000000d', 'Dipu')
on conflict (id) do update set full_name = excluded.full_name;
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
-- Bina leads a team of Kamal; Dipu is on no team
insert into public.memberships (institution_id, user_id, role_key, team_lead_id) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner', null),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'team_leader', null),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor', 'b0000000-0000-4000-8000-00000000000b'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor', null);
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', '11111111-1111-4111-8111-111111111111');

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

insert into public.institutions (id, slug, name, status) values ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values ('22222222-2222-4222-8222-222222222222', 'd0000000-0000-4000-8000-00000000000d', 'owner');
update public.session_context set institution_id = '22222222-2222-4222-8222-222222222222' where user_id = 'd0000000-0000-4000-8000-00000000000d';

create temp table t (name text primary key, v text);
grant all on t to authenticated, service_role;
create function pg_temp.v(p text) returns text language sql as $$ select v from t where name = p $$;
grant execute on function pg_temp.v(text) to authenticated, service_role;
create function pg_temp.lead(p_id text, p_name text, p_phone text, p_more jsonb default '[]') returns jsonb language sql as $$
    select jsonb_build_object('id', p_id, 'form_id', '7001', 'campaign_name', 'Spring ad', 'field_data', jsonb_build_array(
        jsonb_build_object('name', 'full_name', 'values', jsonb_build_array(p_name)),
        jsonb_build_object('name', 'phone_number', 'values', jsonb_build_array(p_phone))) || p_more) $$;
grant execute on function pg_temp.lead(text, text, text, jsonb) to service_role;

set local role authenticated;
select pg_temp.as_user('c');
select throws_ok($$select public.facebook_get()$$, '42501', null, 'A counsellor does not see the setting');
select throws_ok($$select public.facebook_connect_start()$$, '42501', null, 'nor connect a Page');
select throws_ok($$select public.facebook_claim()$$, '42501', null, 'and nobody signed in can take the work');
select pg_temp.as_user('a');
insert into t values ('state', public.facebook_connect_start());

set local role service_role;
select is(public.facebook_connect_open('nonsense'), false, 'An unknown link goes nowhere');
select is(public.facebook_connect_open(pg_temp.v('state')), true, 'The right one opens');
select is(public.facebook_connect_open(pg_temp.v('state')), false, 'once');
insert into t values ('code', public.facebook_connect_back(pg_temp.v('state'),
    '[{"id": "9001", "name": "Test One College", "token": "page-token-1"}, {"id": "9002", "name": "Other", "token": "page-token-2"}]'));
select throws_ok($$select public.facebook_connect_back(pg_temp.v('state'), '[]')$$, 'P0002', null, 'It comes back once');
select ok(pg_temp.v('code') ~ '^[0-9]{6}$', 'The browser shows six digits');

set local role authenticated;
select pg_temp.as_user('a');
select is(public.facebook_connect_code('abc'), null, 'A wrong code gives nothing');
select is(public.facebook_connect_code(pg_temp.v('code')), '[{"id": "9002", "name": "Other", "taken": false}, {"id": "9001", "name": "Test One College", "taken": false}]'::jsonb,
    'The right one gives the Pages, without their tokens');
select throws_ok($$select public.facebook_page_connect('000', '9001')$$, '22023', null, 'No Page without the code');
select throws_ok($$select public.facebook_page_connect(pg_temp.v('code'), '9009')$$, '22023', null, 'nor one that is not on the list');
select public.facebook_page_connect(pg_temp.v('code'), '9001');
select ok(public.facebook_get()::text not like '%page-token%', 'No screen gets a token');

set local role service_role;
select is(public.facebook_claim(), '{"pages": [{"page_id": "9001", "token": "page-token-1", "todo": ["subscribe", "forms"]}], "leads": []}'::jsonb, 'The worker signs up for leads and reads the forms');
select is(public.facebook_claim() -> 'pages', '[]'::jsonb, 'once at a time');
select public.facebook_page_done('9001', 'subscribe');
select public.facebook_page_done('9001', 'forms', null, false,
    '[{"id": "7001", "name": "Admission form", "questions": [{"key": "ssc_gpa", "label": "SSC GPA?"}, {"key": "father", "label": "Father"}]}]');
select is(public.facebook_events('[{"page_id": "9001", "form_id": "7001", "leadgen_id": "5001"}, {"page_id": "9001", "form_id": "7001", "leadgen_id": "5001"},
    {"page_id": "8888", "form_id": "1", "leadgen_id": "5002"}]'), 1, 'A lead is taken once, and only of a Page we know');
select is(public.facebook_claim() -> 'leads', '[{"leadgen_id": "5001", "page_id": "9001", "token": "page-token-1"}]'::jsonb, 'The worker is told to fetch it');

set local role authenticated;
select pg_temp.as_user('a');
select lives_ok($$select public.facebook_form_save('7001', '{"on": true, "map": {"father": "guardian_name"}}')$$, 'A question gets its field');
select throws_ok($$select public.facebook_form_save('7001', '{"map": {"father": "stage_id"}}')$$, '22023', null, 'but not any column');

set local role service_role;
select is(public.facebook_lead_save('9001', pg_temp.lead('5001', 'Rima Khatun', '+880 1300-001111',
    '[{"name": "ssc_gpa", "values": ["4.80"]}, {"name": "father", "values": ["Karim"]}]')), 'new', 'It becomes a lead');
select is(public.facebook_lead_save('9001', pg_temp.lead('5001', 'Rima Khatun', '+880 1300-001111')), 'known', 'once');
select is(public.facebook_lead_save('9001', pg_temp.lead('5003', 'Rima', '01300001111')), 'again', 'The same number again is the same lead');
select is(public.facebook_lead_save('9001', pg_temp.lead('5004', 'Selim', '12345')), 'new', 'A wrong number is not lost');
select is(public.facebook_lead_save('9001', pg_temp.lead('5011', 'Omar', '+971 50 123 4567')), 'new', 'A number of another country');
select is(public.facebook_lead_save('9001', '{"id": "5010", "form_id": "7001", "field_data": [{"name": "full_name", "values": ["X"]}]}'), 'no_phone', 'A form without a number cannot make a lead');
reset role;
select is((select l.name || '|' || l.phone || '|' || l.guardian_name || '|' || l.notes || '|' || s.key || '|' || c.name from public.leads l
    join public.lead_sources s on s.id = l.source_id join public.campaigns c on c.id = l.campaign_id where l.phone = '01300001111'),
    'Rima Khatun|01300001111|Karim|SSC GPA?: 4.80|facebook|Spring ad', 'with every answer, the source and the campaign');
select is((select coalesce(phone, 'none') || '|' || notes from public.leads where name = 'Selim'), 'none|Number needs checking: 12345', 'it asks for a look');
select is((select whatsapp_number from public.leads where name = 'Omar'), '+971501234567', 'can be reached on WhatsApp');
update public.leads set area = 'Mirpur' where name = 'Selim';
select is((select count(*)::int from public.campaigns where name = 'Spring ad'), 1, 'One campaign for the ad');
select is((select count(*)::int from public.leads where institution_id = '11111111-1111-4111-8111-111111111111'), 3, 'Three leads from four');

-- another institution cannot take the Page or see it
set local role authenticated;
select pg_temp.as_user('d');
select is(public.facebook_get() -> 'pages', '[]'::jsonb, 'Another institution sees nothing');
select throws_ok($$select public.facebook_page_do('9001', 'remove')$$, 'P0002', null, 'and removes nothing');

-- the sign-in ends
set local role service_role;
select public.facebook_events('[{"page_id": "9001", "form_id": "7001", "leadgen_id": "5005"}]');
select public.facebook_lead_failed('5005', 'Facebook: token expired', true);
reset role;
select is((select count(*)::int from public.notifications where kind = 'webhook_failing'), 1, 'Owners and admins are told');
select is((select status from private.fb_leads where leadgen_id = '5005'), 'failed', 'and the lead waits');
set local role authenticated;
select pg_temp.as_user('a');
select public.facebook_page_connect(pg_temp.v('code'), '9001');
reset role;
select is((select status from private.fb_leads where leadgen_id = '5005'), 'queued', 'until the Page is connected again');
set local role authenticated;
select pg_temp.as_user('a');
select public.facebook_page_do('9001', 'remove');
set local role service_role;
select is(public.facebook_events('[{"page_id": "9001", "form_id": "7001", "leadgen_id": "5006"}]'), 0, 'After removing nothing more is taken');
select public.facebook_page_done('9001', 'remove', 'Facebook: down');
reset role;
select is((select count(*)::int from private.fb_pages) + (select count(*)::int from private.fb_forms), 0, 'and the token is gone');
select * from finish();
rollback;
