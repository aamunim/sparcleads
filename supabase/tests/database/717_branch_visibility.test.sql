-- A member who works in some branches sees the leads of those branches only (D385).
begin;
create extension if not exists pgtap with schema extensions;
select plan(22);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'), ('b0000000-0000-4000-8000-00000000000b', 'babul@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'chaya@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.branches (id, institution_id, name) values
    ('bbbbbbbb-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Mirpur'),
    ('bbbbbbbb-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'Uttara');
insert into public.courses (id, institution_id, name) values ('cccccccc-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Both places');
insert into public.memberships (institution_id, user_id, role_key, scope) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner', '{"branch_ids": ["bbbbbbbb-0000-4000-8000-000000000001"]}'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'admin', '{"branch_ids": ["bbbbbbbb-0000-4000-8000-000000000001"]}'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'admin', null);
insert into public.session_context (session_id, user_id, institution_id)
select ('5e550000-0000-4000-8000-00000000000' || right(user_id::text, 1))::uuid, user_id, institution_id from public.memberships;
insert into public.leads (id, institution_id, name, phone, branch_id, assigned_to) values
    ('1ead0000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Mirpur lead', '01300000001', 'bbbbbbbb-0000-4000-8000-000000000001', null),
    ('1ead0000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'Uttara lead', '01300000002', 'bbbbbbbb-0000-4000-8000-000000000002', 'b0000000-0000-4000-8000-00000000000b'),
    ('1ead0000-0000-4000-8000-000000000003', '11111111-1111-4111-8111-111111111111', 'No branch', '01300000003', null, null);
insert into public.lead_courses (lead_id, course_id, institution_id)
select id, 'cccccccc-0000-4000-8000-000000000001', institution_id from public.leads;
update public.leads set course_ids = array['cccccccc-0000-4000-8000-000000000001']::uuid[];

-- every place that asks is told the branch
select is((select count(*)::int from pg_proc p where p.proname <> 'lead_visible' and p.prosrc ~ 'lead_visible\s*\('
           and (select count(*) from regexp_matches(p.prosrc, 'lead_visible\s*\(', 'g'))
            <> (select count(*) from regexp_matches(p.prosrc, 'lead_visible\s*\([^()]*banked_at,\s*(\w+\.)?branch_id\)', 'g'))), 0, 'no function forgets the branch');
select is((select count(*)::int from pg_proc where proname = 'lead_visible'), 1, 'there is one lead_visible');
select ok(not has_function_privilege('anon', 'public.lead_visible(uuid, uuid, uuid, uuid[], timestamptz, uuid, timestamptz, uuid)', 'execute'), 'not for visitors');

create function pg_temp.as_user(p text) returns text language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
create function pg_temp.seen() returns text language sql as $$ select string_agg(name, ', ' order by name) from public.leads $$;
create function pg_temp.set(p text, p_changes jsonb) returns jsonb language sql as $$
    select public.update_lead(('1ead0000-0000-4000-8000-00000000000' || p)::uuid, p_changes,
        (select version from public.leads where id = ('1ead0000-0000-4000-8000-00000000000' || p)::uuid)) $$;
insert into public.institution_modules (institution_id, module_key, enabled) values ('11111111-1111-4111-8111-111111111111', 'ai', true),
    ('11111111-1111-4111-8111-111111111111', 'supervisor', true)
on conflict (institution_id, module_key) do update set enabled = true;
set local role authenticated;

select pg_temp.as_user('b');
select is(pg_temp.seen(), 'Mirpur lead, No branch', 'The Mirpur member sees Mirpur and leads with no branch, not even an own one of Uttara');
select is(public.lead_get('1ead0000-0000-4000-8000-000000000001') #>> '{lead,name}', 'Mirpur lead', 'a Mirpur lead opens');
select throws_ok($$select public.lead_get('1ead0000-0000-4000-8000-000000000002')$$, null, 'This lead no longer exists.', 'one of Uttara does not');
select throws_ok($$select pg_temp.set('3', '{"branch_id": "bbbbbbbb-0000-4000-8000-000000000002"}')$$,
    '42501', 'Pick a branch you work in.', 'It cannot be moved to a branch the member does not work in');
select lives_ok($$select pg_temp.set('3', '{"branch_id": "bbbbbbbb-0000-4000-8000-000000000001"}')$$, 'to the own branch it can');
select lives_ok($$select pg_temp.set('3', '{"branch_id": null}')$$, 'and to none');
select is(public.supervisor_tasks() @> '[{"lead_id": "1ead0000-0000-4000-8000-000000000002"}]', false, 'The task list leaves it out');

select pg_temp.as_user('c');
select is(pg_temp.seen(), 'Mirpur lead, No branch, Uttara lead', 'A member with no limit sees all');
select lives_ok($$select pg_temp.set('2', '{"assigned_to": null}')$$, 'The Uttara lead is taken back');
select throws_ok($$select pg_temp.set('2', '{"assigned_to": "b0000000-0000-4000-8000-00000000000b"}')$$,
    '42501', 'This person cannot see leads of this branch.', 'and cannot be given to the Mirpur member again');
select is(public.hand_over_leads(array['1ead0000-0000-4000-8000-000000000001', '1ead0000-0000-4000-8000-000000000002']::uuid[],
    'b0000000-0000-4000-8000-00000000000b') #>> '{skipped,0,reason}', 'branch', 'Handing over skips it with the reason');
select is((select assigned_to from public.leads where id = '1ead0000-0000-4000-8000-000000000001'), 'b0000000-0000-4000-8000-00000000000b'::uuid, 'and gives the other');
select lives_ok($$select public.member_scope_save('b0000000-0000-4000-8000-00000000000b', array['bbbbbbbb-0000-4000-8000-000000000002']::uuid[], null)$$, 'The member moves to Uttara');

select pg_temp.as_user('b');
select is(pg_temp.seen(), 'No branch, Uttara lead', 'and sees the other side at once');

select pg_temp.as_user('a');
select is(pg_temp.seen(), 'Mirpur lead, No branch, Uttara lead', 'The owner always sees all');
reset role;

select is(private.scope_branches('{"course_ids": []}'), null, 'A limit by class is no limit by branch');
select is(private.scope_branches(null), null, 'nor is no limit');
select ok(private.user_sees_branch('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', null), 'No branch is for everybody');
select ok(not private.user_sees_branch('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b',
    'bbbbbbbb-0000-4000-8000-000000000001'), 'Mirpur is not theirs any more');
select * from finish();
rollback;
