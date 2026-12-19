-- Help and practice mode in the app (D245, §1.32): starter content, practice status, sample leads,
-- checklist ticks and reset.
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');

create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table k (name text primary key, id uuid);
grant all on k to authenticated;

-- 1–2. starter content for everyone
set local role authenticated;
select pg_temp.as_user('c');
select ok((select count(*) from jsonb_array_elements(public.help_bundle(100) -> 'articles') a
           where a ->> 'key' in ('first-day', 'after-call')) = 2, 'starter articles reach a counsellor');
select is((select count(*)::int from jsonb_array_elements(public.help_bundle(100) -> 'tours') t
           where t ->> 'key' in ('home', 'leads', 'lead')), 3, 'and the three starter tours');

-- 3–5. practice follows its module
select is((public.practice_status() ->> 'available')::boolean, true, 'practice is on by default');
select is((public.practice_status() ->> 'in_practice')::boolean, false, 'this is the live institution');
reset role;
insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed)
values ('11111111-1111-4111-8111-111111111111', 'practice', false, true);
set local role authenticated;
select is((public.practice_status() ->> 'available')::boolean, false, 'with the module off, practice cannot be opened');
reset role;
update public.institution_modules set enabled = true
where institution_id = '11111111-1111-4111-8111-111111111111' and module_key = 'practice';
set local role authenticated;

-- 6. sample leads only inside practice
select throws_ok($$select public.practice_seed_mine()$$, '42501', null, 'sample leads only inside practice');
insert into k select 'space', public.practice_enter();
reset role;
update public.session_context set institution_id = (select id from k where name = 'space')
where session_id = '5e550000-0000-4000-8000-00000000000c';
set local role authenticated;

-- 7–10. inside practice
select is((public.practice_status() ->> 'in_practice')::boolean, true, 'now inside practice');
select is(public.practice_status() ->> 'live_id', '11111111-1111-4111-8111-111111111111', 'with the live institution to go back to');
select is(public.practice_seed_mine(), 12, 'twelve sample leads');
select is(public.practice_seed_mine(), 0, 'not again while I have them');
reset role;
select ok((select bool_and(public.is_fake_mobile(phone)) from public.leads where institution_id = (select id from k where name = 'space')),
    'every sample number is in the fake range');

-- 12. the checklist ticks from what was done in practice
select set_config('request.jwt.claims', '', true);
update public.leads set stage_id = (select id from public.pipeline_stages s
    where s.institution_id = (select id from k where name = 'space') and s.key = 'campus_visit')
where id = (select id from public.leads where institution_id = (select id from k where name = 'space') order by created_at desc limit 1);
set local role authenticated;
select pg_temp.as_user('c');
select ok(public.practice_status() -> 'tasks' ? 'move_to_visit', 'moving a lead to campus visit ticks the checklist');
reset role;
select ok(exists (select 1 from public.practice_progress where institution_id = '11111111-1111-4111-8111-111111111111'
                  and task = 'move_to_visit'), 'the tick is kept on the live institution');

-- 14. reset gives fresh leads
set local role authenticated;
select is(public.practice_seed_mine(true), 12, 'reset puts my sample leads in the trash and gives new ones');

select * from finish();
rollback;
