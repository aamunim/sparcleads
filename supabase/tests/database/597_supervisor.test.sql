-- Supervisor (§7.3, 7-D): the clamped setting, the rules raising and closing findings, who sees which,
-- marking, today's tasks, the Home card, the brief, the day-end summary and the tick.
begin;
create extension if not exists pgtap with schema extensions;
select plan(27);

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
-- Bina leads Kamal; Dipu is on no team
insert into public.memberships (institution_id, user_id, role_key, team_lead_id) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin', null),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'team_leader', null),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor', 'b0000000-0000-4000-8000-00000000000b'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor', null);
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', '11111111-1111-4111-8111-111111111111');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table t (name text primary key, v jsonb);
grant all on t to authenticated;
create function pg_temp.stage(p text) returns uuid language sql as $$
    select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = p $$;

-- the setting is clamped: a bad stored value (as an older version could have saved) never stops the supervisor
set local session_replication_role = replica;
insert into public.app_settings (institution_id, key, value) values ('11111111-1111-4111-8111-111111111111', 'supervisor',
    '{"start_hour": 30, "end_hour": 2, "off_days": [5, 9, "x"], "rules": {"followup_late": {"hours": 999}, "stuck": {"on": "maybe"}}}');
set local session_replication_role = origin;
select is((select jsonb_build_array(s -> 'start_hour', s -> 'end_hour', s -> 'off_days', s #> '{rules,followup_late,hours}',
                                    s #> '{rules,stuck,on}', s #> '{rules,new_lead,minutes}')
           from (select private.supervisor_setting('11111111-1111-4111-8111-111111111111') s) x),
    '[22, 23, [5], 48, true, 60]'::jsonb, 'Every setting is clamped and filled in');
update public.app_settings set value = '{"rules": {"followup_late": {"hours": 1}, "no_calls": {"on": false}}}'
where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'supervisor';

set local role authenticated;
select pg_temp.as_user('c');
select is(public.supervisor_home() ->> 'on', 'false', 'Off until the module is on');
reset role;
insert into public.institution_modules (institution_id, module_key, enabled) values
    ('11111111-1111-4111-8111-111111111111', 'ai', true), ('11111111-1111-4111-8111-111111111111', 'supervisor', true);

-- Kamal: a new lead not called for 2 hours, a late follow-up, a hot lead quiet for a week; one lead with nobody
insert into public.leads (id, institution_id, name, phone, stage_id, assigned_to, created_at, score, last_contacted_at) values
    ('1ead0000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Rahim', '01300000101', pg_temp.stage('new'),
     'c0000000-0000-4000-8000-00000000000c', now() - interval '2 hours', null, null),
    ('1ead0000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'Karim', '01300000102', pg_temp.stage('new'),
     'c0000000-0000-4000-8000-00000000000c', now() - interval '20 days', 20, now() - interval '1 day'),
    ('1ead0000-0000-4000-8000-000000000003', '11111111-1111-4111-8111-111111111111', 'Jamal', '01300000103', pg_temp.stage('new'),
     'c0000000-0000-4000-8000-00000000000c', now() - interval '20 days', 85, now() - interval '7 days'),
    ('1ead0000-0000-4000-8000-000000000004', '11111111-1111-4111-8111-111111111111', 'Nobody', '01300000104', pg_temp.stage('new'),
     null, now() - interval '5 hours', null, null),
    ('1ead0000-0000-4000-8000-000000000005', '11111111-1111-4111-8111-111111111111', 'Dipu lead', '01300000105', pg_temp.stage('new'),
     'd0000000-0000-4000-8000-00000000000d', now() - interval '3 hours', null, null);
-- the lead triggers fix created_at and the score; set the story directly
set local session_replication_role = replica;
update public.leads set created_at = now() - interval '2 hours', score = null, last_contacted_at = null, call_attempts = 0
where id = '1ead0000-0000-4000-8000-000000000001';
update public.leads set created_at = now() - interval '20 days', score = 20, last_contacted_at = now() - interval '1 day', call_attempts = 1
where id = '1ead0000-0000-4000-8000-000000000002';
update public.leads set created_at = now() - interval '20 days', score = 85, last_contacted_at = now() - interval '7 days', call_attempts = 1
where id = '1ead0000-0000-4000-8000-000000000003';
update public.leads set assigned_to = null where id = '1ead0000-0000-4000-8000-000000000004';
update public.leads set assigned_to = 'd0000000-0000-4000-8000-00000000000d' where id = '1ead0000-0000-4000-8000-000000000005';
update public.leads set assigned_to = 'c0000000-0000-4000-8000-00000000000c' where id in ('1ead0000-0000-4000-8000-000000000001', '1ead0000-0000-4000-8000-000000000002', '1ead0000-0000-4000-8000-000000000003');
update public.leads set created_at = now() - interval '5 hours', score = null, last_contacted_at = null, call_attempts = 0
where id in ('1ead0000-0000-4000-8000-000000000004', '1ead0000-0000-4000-8000-000000000005');
set local session_replication_role = origin;
insert into public.follow_ups (institution_id, lead_id, due_at, created_by) values
    ('11111111-1111-4111-8111-111111111111', '1ead0000-0000-4000-8000-000000000002', now() - interval '3 hours',
     'c0000000-0000-4000-8000-00000000000c');

insert into t values ('run', private.supervisor_run('11111111-1111-4111-8111-111111111111', true));
select is((select string_agg(rule, ',' order by rule) from public.supervisor_findings where status = 'open'),
    'followup_late,hot_idle,new_lead,new_lead,unassigned', 'The rules raise the findings');
select is((select severity || ':' || audience from public.supervisor_findings where rule = 'unassigned'), 'urgent:admins',
    'Unassigned is urgent, for admins');
insert into t values ('run2', private.supervisor_run('11111111-1111-4111-8111-111111111111', true));
select is((select (v ->> 'new')::int from t where name = 'run2'), 0, 'A second run raises nothing again');

-- who sees what
set local role authenticated;
select pg_temp.as_user('c');
select is((select string_agg(e ->> 'rule', ',' order by e ->> 'rule') from jsonb_array_elements(public.supervisor_findings_list('mine')) e),
    'followup_late,hot_idle,new_lead', 'Kamal sees his own');
select is((select count(*)::int from public.supervisor_findings), 3, '... and RLS shows him only those');
select throws_ok($$ select public.supervisor_team() $$, '42501', null, 'A caller has no team view');
select pg_temp.as_user('b');
select is((select count(*)::int from jsonb_array_elements(public.supervisor_findings_list('team'))), 3, 'His Team Lead sees his findings');
select is((select count(*)::int from jsonb_array_elements(public.supervisor_findings_list('team')) e where e ->> 'rule' = 'unassigned'), 0,
    '... but not the admins'' ones');
select throws_ok($$ select public.supervisor_findings_list('all', 'd0000000-0000-4000-8000-00000000000d') $$, '42501', null,
    'A Team Lead cannot look at someone outside the team');
select pg_temp.as_user('a');
select is((select count(*)::int from jsonb_array_elements(public.supervisor_findings_list('all'))), 5, 'An admin sees everything');
select is((public.supervisor_home() -> 'team' ->> 'urgent')::int, 4, 'The admin''s Home card counts the team');

-- marking
select pg_temp.as_user('c');
insert into t values ('fl', (select jsonb_agg(e ->> 'id') from jsonb_array_elements(public.supervisor_findings_list('mine')) e
                             where e ->> 'rule' = 'hot_idle'));
select is(public.supervisor_mark(array[(select (v ->> 0)::uuid from t where name = 'fl')], 'wrong'), 1, 'A caller marks it');
reset role;
select is((select status from public.supervisor_findings where rule = 'hot_idle'), 'done', '... "wrong" by a caller counts as done');
select private.supervisor_run('11111111-1111-4111-8111-111111111111', true);
select is((select count(*)::int from public.supervisor_findings where rule = 'hot_idle' and status = 'open'), 0,
    'Done stays quiet for the rest of the day');
set local role authenticated;
select pg_temp.as_user('c');
select is(public.supervisor_mark(array(select (e ->> 'id')::uuid from jsonb_array_elements(public.supervisor_findings_list('mine')) e
                                       where e ->> 'rule' = 'new_lead'), 'snoozed', 3), 1, 'Snooze for later');
select is((select count(*)::int from jsonb_array_elements(public.supervisor_findings_list('mine')) e where e ->> 'rule' = 'new_lead'), 0,
    '... and it leaves the list');

-- something done → fixed by itself
reset role;
update public.follow_ups set status = 'done', completed_at = now() where lead_id = '1ead0000-0000-4000-8000-000000000002';
insert into t values ('run3', private.supervisor_run('11111111-1111-4111-8111-111111111111', false));
select is((select status from public.supervisor_findings where rule = 'followup_late'), 'fixed', 'A done follow-up closes its finding');
-- a lead handed to someone else takes its finding along
set local session_replication_role = replica;
update public.leads set assigned_to = 'd0000000-0000-4000-8000-00000000000d' where id = '1ead0000-0000-4000-8000-000000000001';
set local session_replication_role = origin;
select private.supervisor_run('11111111-1111-4111-8111-111111111111', false);
select is((select user_id::text from public.supervisor_findings where key = 'new_lead:1ead0000-0000-4000-8000-000000000001'),
    'd0000000-0000-4000-8000-00000000000d', 'A handed-over lead takes its finding along');

-- today's tasks
set local role authenticated;
select pg_temp.as_user('d');
select is((select string_agg(e ->> 'kind' || ':' || (e ->> 'name'), ',') from jsonb_array_elements(public.supervisor_tasks()) e),
    'new:Dipu lead,new:Rahim', 'Today''s list: new leads not called, oldest first');
select pg_temp.as_user('c');
select is((select string_agg(e ->> 'kind', ',') from jsonb_array_elements(public.supervisor_tasks()) e), 'golden',
    'A hot lead quiet for days is on the list');
select pg_temp.as_user('a');
select ok(public.supervisor_check_now() ? 'open', 'An admin can run the supervisor now');
select pg_temp.as_user('c');
select throws_ok($$ select public.supervisor_check_now() $$, '42501', null, '... a caller cannot');

-- brief and day-end
reset role;
select is(private.supervisor_send_briefs('11111111-1111-4111-8111-111111111111'), 1, 'The brief goes only to people with work today');
select is((select count(*)::int from public.notifications where kind = 'supervisor' and user_id = 'd0000000-0000-4000-8000-00000000000d'),
    1, '... one each');
select ok(private.supervisor_send_day_end('11111111-1111-4111-8111-111111111111') = 2,
    'The day-end summary goes to the admin and the Team Lead');

select * from finish();
rollback;
