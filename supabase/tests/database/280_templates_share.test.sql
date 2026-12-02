-- Message templates and sharing leads on WhatsApp (spec §5.1, §2.20).
begin;
create extension if not exists pgtap with schema extensions;
select plan(26);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipa@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', '11111111-1111-4111-8111-111111111111');
update public.profiles set full_name = 'Kamal', whatsapp_number = '01711999999' where id = 'c0000000-0000-4000-8000-00000000000c';
update public.profiles set full_name = 'Asha' where id = 'a0000000-0000-4000-8000-00000000000a';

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


select is((select count(*)::int from public.message_templates where institution_id = '11111111-1111-4111-8111-111111111111' and is_shared), 6,
    'six shared templates are seeded');
select is((select count(*)::int from public.roles where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'counsellor'
    and 'leads.share' = any (permissions)), 1, 'counsellors may share by default');

reset role;
insert into public.courses (id, institution_id, name) values
    ('c1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'B.Ed'),
    ('c1000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'M.Ed');
select pg_temp.as_user('c');
set local role authenticated;
insert into k values ('l1', public.create_lead('{"name": "Rahim Uddin", "phone": "01711000001"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01711000002"}', array['c1000000-0000-4000-8000-000000000002'::uuid]));

-- the sheet list and the context
select is(jsonb_array_length(public.templates_list('whatsapp', pg_temp.s('l1')) -> 'templates'), 6, 'the sheet lists the seeds');
select is((public.template_context(pg_temp.s('l1')) -> 'values' ->> 'first_name'), 'Rahim', 'first name');
select is((public.template_context(pg_temp.s('l1')) -> 'values' ->> 'course'), 'B.Ed', 'course');
select is((public.template_context(pg_temp.s('l1')) -> 'values' ->> 'institute'), 'Test One', 'institute falls back to the institution name');
select is((public.template_context(pg_temp.s('l1')) -> 'consent' -> 'whatsapp' ->> 'allow'), 'true', 'consent answer is there');

-- a counsellor: own templates only, not shared
select throws_ok($$select public.template_save(null, '{"name": "Mine", "body": "Hi", "is_shared": true}')$$, '42501',
    'Only an admin can add a shared template.', 'no shared template for a counsellor');
insert into k values ('t1', public.template_save(null, '{"name": "Mine", "body": "Hi {first_name}", "channels": ["whatsapp"],
    "course_ids": ["c1000000-0000-4000-8000-000000000002"]}'));
select is((select is_shared from public.message_templates where id = pg_temp.s('t1')), false, 'saved as personal');
select throws_ok($$select public.template_save(null, '{"name": "mine", "body": "Hi"}')$$, '23505',
    'A template with this name already exists.', 'names are unique per person');
select throws_ok($$select public.template_save(null, '{"name": "Open", "body": "Hi {first_name"}')$$, '22023',
    'Close the detail: {first_name', 'an open brace is refused');
select is(jsonb_array_length(public.templates_list('whatsapp', pg_temp.s('l1')) -> 'templates'), 6,
    'a template for M.Ed does not show for a B.Ed lead');
select is(jsonb_array_length(public.templates_list('sms', pg_temp.s('l1')) -> 'templates'), 6, 'nor a WhatsApp-only one for SMS');
select throws_ok(format($$select public.template_save(%L, '{"name": "x", "body": "y"}')$$,
    (select id from public.message_templates where is_shared and institution_id = '11111111-1111-4111-8111-111111111111' limit 1)),
    '42501', 'You can change only your own templates.', 'a shared template is not the counsellor''s to change');
select is((select count(*)::int from public.message_templates where not is_shared), 1, 'RLS shows the own template');

-- sent: one call log, use_count + 1
select ok(public.log_template_sent(pg_temp.s('l1'), (select id from public.message_templates where is_shared and sort_order = 1
    and institution_id = '11111111-1111-4111-8111-111111111111'), 'whatsapp', true) is not null, 'logged');
select is((select notes from public.call_logs where lead_id = pg_temp.s('l1') and template_id is not null), 'Template: 👋 স্বাগতম (edited)',
    'the note names the template');
select is((select use_count from public.message_templates where is_shared and sort_order = 1
    and institution_id = '11111111-1111-4111-8111-111111111111'), 1, 'use count went up');

-- the admin: settings and shared templates
select pg_temp.as_user('a');
select ok((public.templates_list()) ->> 'can_manage' = 'true', 'the admin may manage');
select is(jsonb_array_length(public.templates_list() -> 'templates'), 6, 'the admin does not see Kamal''s own template');

-- share
select pg_temp.as_user('a');
select is(jsonb_array_length(public.share_people()), 1, 'Kamal has a WhatsApp number');
select is((public.lead_share_info(array[pg_temp.s('l2'), pg_temp.s('l1')])) -> 1 ->> 'course', 'B.Ed', 'share fields, in the order asked');
select throws_ok(format('select public.lead_share_info(%L)', (select array_agg(gen_random_uuid()) from generate_series(1, 51))), '54000',
    'Share at most 50 leads at a time.', 'at most 50');
select is(public.log_lead_share(array[pg_temp.s('l1'), pg_temp.s('l2')], 'c0000000-0000-4000-8000-00000000000c', array['name', 'phone']), 2,
    'one line per lead');

-- "Who can use them": some roles
reset role;
insert into public.app_settings (institution_id, key, value) values ('11111111-1111-4111-8111-111111111111', 'message_templates',
    '{"enabled": true, "who": {"mode": "roles", "roles": ["team_leader"], "user_ids": []}, "tap": "sheet"}');
set local role authenticated;
select pg_temp.as_user('c');
select is((public.templates_list()) ->> 'can_use', 'false', 'a counsellor is not in the chosen roles');
reset role;
update public.app_settings set value = jsonb_set(value, '{who,roles}', '["counsellor"]')
where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'message_templates';
set local role authenticated;
select is((public.templates_list()) ->> 'can_use', 'true', 'and is once the role is chosen');

select * from finish();
rollback;
