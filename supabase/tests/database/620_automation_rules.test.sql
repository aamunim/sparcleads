-- Settings → Rules, second part (D232): automation rules. Events queue once, the worker runs the actions
-- as the system, conditions and limits skip, test on a lead changes nothing, five failures pause the rule.
begin;
create extension if not exists pgtap with schema extensions;
select plan(18);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true)
$$;
insert into public.tags (id, institution_id, name) values
    ('7a900000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Late');

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;

set local role authenticated;
select pg_temp.as_user('c');
insert into k values ('hot', public.create_lead('{"name": "Rahim", "phone": "01300000621", "rating": "hot"}'));
insert into k values ('cold', public.create_lead('{"name": "Karim", "phone": "01300000622", "rating": "cold"}'));
select throws_ok($$select public.rules_list()$$, '42501', null, 'a counsellor cannot open automation rules');

select pg_temp.as_user('a');
select throws_ok($$select public.rule_save(null, '{"name": "Welcome", "status": "active", "trigger": {"type": "lead_added"},
    "actions": [{"type": "sms"}]}')$$, '22023', null, 'turning on a rule needs every choice made (the SMS template)');
select lives_ok($$select public.rule_save(null, '{"name": "Welcome", "trigger": {"type": "lead_added"}, "actions": [{"type": "sms"}]}')$$,
    'a draft may leave the template for later');
insert into k select 'r1', (public.rule_save(null, jsonb_build_object('name', 'No answer → tag', 'status', 'active',
    'trigger', jsonb_build_object('type', 'call_saved', 'outcome', 'no_answer'),
    'conditions', jsonb_build_array(jsonb_build_object('type', 'rating', 'values', jsonb_build_array('hot', 'warm'))),
    'actions', jsonb_build_array(jsonb_build_object('type', 'tag_add', 'tag_id', '7a900000-0000-4000-8000-000000000001'),
                                 jsonb_build_object('type', 'next_call', 'unit', 'hours', 'n', 2)),
    'limits', jsonb_build_object('once_days', 7))) ->> 'id')::uuid;
select is((public.rule_test(jsonb_build_object('trigger', jsonb_build_object('type', 'call_saved'),
        'actions', jsonb_build_array(jsonb_build_object('type', 'tag_add', 'tag_id', '7a900000-0000-4000-8000-000000000001'))),
        (select id from k where name = 'hot')) -> 'steps' -> 0 ->> 'status'), 'would', 'test on a lead says what would happen');
select is((select count(*)::int from public.lead_tags where lead_id = (select id from k where name = 'hot')), 0, 'and changes nothing');

select pg_temp.as_user('c');
select public.log_call((select id from k where name = 'hot'), 'no_answer');
select public.log_call((select id from k where name = 'cold'), 'no_answer');
select public.log_call((select id from k where name = 'cold'), 'connected');
reset role;
select set_config('request.jwt.claims', '', true);
select is((select count(*)::int from public.rule_queue where rule_id = (select id from k where name = 'r1')), 2,
    'only the matching calls queue a run');
select is(private.rule_emit('11111111-1111-4111-8111-111111111111', (select id from k where name = 'hot'), 'call_saved',
    '{"outcome": "no_answer"}', (select id::text from public.call_logs where lead_id = (select id from k where name = 'hot'))), 0,
    'the same event fired again does not queue twice');

select is(private.rule_tick(), 2, 'the worker runs both');
select ok(exists (select 1 from public.lead_tags where lead_id = (select id from k where name = 'hot')
    and tag_id = '7a900000-0000-4000-8000-000000000001'), 'the hot lead got the tag');
select ok((select next_follow_up_at from public.leads where id = (select id from k where name = 'hot'))
    between now() + interval '119 minutes' and now() + interval '121 minutes', 'and its next call in 2 hours');
select ok(exists (select 1 from public.lead_activity where lead_id = (select id from k where name = 'hot') and action = 'rule_applied'),
    'the timeline names the rule');
select is((select reason from public.rule_runs where lead_id = (select id from k where name = 'cold')), 'condition',
    'the cold lead is skipped by the condition');

set local role authenticated;
select pg_temp.as_user('c');
select public.log_call((select id from k where name = 'hot'), 'no_answer');
reset role;
select set_config('request.jwt.claims', '', true);
select private.rule_tick();
select is((select reason from public.rule_runs where lead_id = (select id from k where name = 'hot') order by id desc limit 1), 'once',
    'once per lead in 7 days');

-- A chain deeper than 3 stops.
select set_config('app.rule_depth', '3', true);
select private.rule_emit('11111111-1111-4111-8111-111111111111', (select id from k where name = 'hot'), 'call_saved',
    '{"outcome": "no_answer"}', 'chain-test');
select set_config('app.rule_depth', '', true);
select private.rule_tick();
select is((select reason from public.rule_runs where lead_id = (select id from k where name = 'hot') order by id desc limit 1), 'chain',
    'a rule chain deeper than 3 is stopped');

-- Escalating with no Team Leader fails; five failures in a row pause the rule and tell the admin.
set local role authenticated;
select pg_temp.as_user('a');
insert into k select 'r2', (public.rule_save(null, '{"name": "Escalate", "status": "active", "trigger": {"type": "call_saved"},
    "actions": [{"type": "escalate"}]}') ->> 'id')::uuid;
select is((public.rule_save((select id from k where name = 'r2'), '{"name": "Escalate late", "status": "active",
    "trigger": {"type": "call_saved"}, "actions": [{"type": "escalate"}]}') ->> 'version')::int, 2, 'a changed rule is a new version');
reset role;
select set_config('request.jwt.claims', '', true);
select private.rule_emit('11111111-1111-4111-8111-111111111111', (select id from k where name = 'cold'), 'call_saved',
    '{"outcome": "busy"}', 'busy-' || g) from generate_series(1, 5) g;
select private.rule_tick();
select is((select status from public.rules where id = (select id from k where name = 'r2')), 'auto_paused',
    'five failures in a row pause the rule');
select ok(exists (select 1 from public.notifications where kind = 'rule_paused' and user_id = 'a0000000-0000-4000-8000-00000000000a'),
    'the admin is told');

set local role authenticated;
select pg_temp.as_user('a');
select is(jsonb_array_length(public.rule_runs((select id from k where name = 'r2'), 'error') -> 'runs'), 5, 'the history lists the failed runs');
reset role;

select * from finish();
rollback;
