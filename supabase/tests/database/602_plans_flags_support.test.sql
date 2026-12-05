-- Plans and limits, feature flags and support mode (§8.2 items 4–6, 8-C).
begin;
create extension if not exists pgtap with schema extensions;
select plan(30);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bina@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('f0000000-0000-4000-8000-00000000000f', 'platform@test.invalid'),
    ('e0000000-0000-4000-8000-00000000000e', 'support@test.invalid');
insert into public.profiles (id, full_name) values
    ('a0000000-0000-4000-8000-00000000000a', 'Asha Khan'), ('e0000000-0000-4000-8000-00000000000e', 'Sumi Support')
on conflict (id) do update set full_name = excluded.full_name;
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111');
insert into public.platform_admins (user_id, role) values
    ('f0000000-0000-4000-8000-00000000000f', 'owner'), ('e0000000-0000-4000-8000-00000000000e', 'support');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal2')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table t (name text primary key, v text);
grant all on t to authenticated;

set local role authenticated;
-- Plans
select pg_temp.as_user('a');
select is(public.plan_status() -> 'plan', 'null'::jsonb, 'No plan means no limits');
select throws_ok($$select public.platform_set_plan('11111111-1111-4111-8111-111111111111', 'trial', 'monthly', 'x')$$, '42501', null,
    'Only the platform sets a plan');
select pg_temp.as_user('f');
select is((public.platform_plan_save('tiny', 'Tiny', 'টাইনি', false, 100, 1000,
    '{"members": {"max": 2, "mode": "hard"}, "open_leads": {"max": 1, "mode": "soft"}, "branches": {"max": 0, "mode": "hard"}, "nonsense": {"max": 9}}', array['leads', 'sms', 'nope'])
    ->> 'version')::int, 1, 'A new plan starts at version 1');
select ok(public.platform_plans() @> '[{"key": "tiny"}]', 'Plans are listed');
reset role;
select is((select limits ? 'nonsense' from public.plan_versions v join public.plans p on p.id = v.plan_id where p.key = 'tiny'), false,
    'Unknown meters are dropped');
select is((select modules from public.plan_versions v join public.plans p on p.id = v.plan_id where p.key = 'tiny'), array['leads', 'sms'],
    'Unknown modules are dropped');
set local role authenticated;
select pg_temp.as_user('f');
select lives_ok($$select public.platform_set_plan('11111111-1111-4111-8111-111111111111', 'tiny', 'monthly', 'Small pilot')$$,
    'Putting the institution on a plan');
reset role;
select is((select plan_allowed from public.institution_modules where institution_id = '11111111-1111-4111-8111-111111111111'
           and module_key = 'ai'), false, 'Modules outside the plan are not allowed');
select is((select count(*)::int from public.platform_audit where action = 'plan.set'), 1, 'Setting a plan is audited');
select throws_ok($$insert into public.branches (institution_id, name) values ('11111111-1111-4111-8111-111111111111', 'Uttara')$$,
    'P0001', 'Your plan allows 0 branches. Upgrade the plan to add more.', 'A hard limit stops a new branch');
insert into public.leads (institution_id, name, phone, stage_id) values
    ('11111111-1111-4111-8111-111111111111', 'Rahim Uddin', '01300000101',
     (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new')),
    ('11111111-1111-4111-8111-111111111111', 'Karim Mia', '01300000102',
     (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new'));
select is((select count(*)::int from public.leads where institution_id = '11111111-1111-4111-8111-111111111111'), 2,
    'A soft limit lets leads in');
set local role authenticated;
select pg_temp.as_user('a');
select is((select m ->> 'level' from jsonb_array_elements(public.plan_status() -> 'meters') m where m ->> 'meter' = 'open_leads'), 'full',
    'and shows the meter full');
select is((select m ->> 'level' from jsonb_array_elements(public.plan_status() -> 'meters') m where m ->> 'meter' = 'members'), 'full',
    'Members are at the limit');
reset role;
select ok(private.plan_limits_tick() >= 1, 'The daily check tells the owner');
select is(private.plan_limits_tick(), 0, 'once a month per meter');

-- Feature flags
set local role authenticated;
select pg_temp.as_user('f');
select lives_ok($$select public.platform_flag_save('new_board', 'New board', 'off', 0, false, 'First test')$$, 'A new flag');
select pg_temp.as_user('a');
select is(public.my_feature_flags() ->> 'new_board', 'false', 'An off flag is off');
select pg_temp.as_user('f');
select lives_ok($$select public.platform_flag_target('new_board', '11111111-1111-4111-8111-111111111111', true, 'Pilot')$$,
    'Turning it on for one institution');
select pg_temp.as_user('a');
select is(public.my_feature_flags() ->> 'new_board', 'true', 'It is on there');
select pg_temp.as_user('f');
select public.platform_flag_save('new_board', 'New board', 'all', 0, true, 'Broken, kill it');
select pg_temp.as_user('a');
select is(public.my_feature_flags() ->> 'new_board', 'false', 'The kill switch wins');

-- Support mode
select pg_temp.as_user('e');
select throws_ok($$select public.platform_support_config('11111111-1111-4111-8111-111111111111')$$, '42501', null,
    'No access without a grant');
insert into t values ('g', public.platform_support_request('11111111-1111-4111-8111-111111111111', 'Fix the stage names', 'fix', 'admin', 1));
reset role;
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-4000-8000-00000000000a' and kind = 'support_access'), 1,
    'The Super Admin is asked');
set local role authenticated;
select pg_temp.as_user('b');
select throws_ok($$select public.support_grant_answer((select v::uuid from t where name = 'g'), true)$$, '42501', null,
    'Only the Super Admin answers');
select pg_temp.as_user('a');
select is(public.support_grant_answer((select v::uuid from t where name = 'g'), true) ->> 'state', 'active', 'The owner allows it');
select pg_temp.as_user('b');
select is(public.support_banner() ->> 'access', 'fix', 'Members see the banner');
select pg_temp.as_user('e');
select ok(public.platform_support_config('11111111-1111-4111-8111-111111111111') #> '{config,parts,stages}' is not null,
    'Support reads the setup');
select is((public.platform_support_fix('11111111-1111-4111-8111-111111111111', 'stages',
    '[{"key": "contacted", "name": "Talked once"}]', 'Owner asked') ->> 'changed')::int, 1, 'and fixes a stage');
reset role;
select ok((select count(*) from public.audit_log where institution_id = '11111111-1111-4111-8111-111111111111'
           and action in ('support.viewed', 'support.changed')) = 2, 'Both are in the institution''s audit log');
set local role authenticated;
select pg_temp.as_user('a');
select lives_ok($$select public.support_grant_end((select v::uuid from t where name = 'g'))$$, 'The owner ends it');
select pg_temp.as_user('e');
select throws_ok($$select public.platform_support_config('11111111-1111-4111-8111-111111111111')$$, '42501', null,
    'Ended access gives nothing');

select * from finish();
rollback;
