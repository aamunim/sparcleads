-- Settings → Rules, automation (D266): Wait and Branch steps and AND / OR conditions. An any-group matches when one
-- item does; a wait queues the rest for later; the branch checks the lead at that step; pausing drops the waits.
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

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
insert into k values ('hot', public.create_lead('{"name": "Rahim", "phone": "01300000649", "rating": "hot"}'));
insert into k values ('cold', public.create_lead('{"name": "Karim", "phone": "01300000650", "rating": "cold"}'));
insert into k values ('warm', public.create_lead('{"name": "Salma", "phone": "01300000651", "rating": "warm"}'));

select pg_temp.as_user('a');
-- AND / OR: one any-group; warm matches neither item.
select is(public.rule_test('{"trigger": {"type": "call_saved"}, "conditions": [{"type": "group", "op": "any", "items": [
        {"type": "rating", "values": ["hot"]}, {"type": "rating", "values": ["cold"]}]}], "actions": [{"type": "escalate"}]}',
        (select id from k where name = 'cold')) ->> 'skipped', null, 'an any-group matches when one of its items does');
select is(public.rule_test('{"trigger": {"type": "call_saved"}, "conditions": [{"type": "group", "op": "any", "items": [
        {"type": "rating", "values": ["hot"]}, {"type": "rating", "values": ["cold"]}]}], "actions": [{"type": "escalate"}]}',
        (select id from k where name = 'warm')) ->> 'condition', 'any', 'and skips when none does');
select throws_ok($$select public.rule_save(null, '{"name": "Nested", "trigger": {"type": "call_saved"}, "conditions": [{"type": "group",
    "op": "any", "items": [{"type": "group", "op": "all", "items": [{"type": "day", "working": true}]}]}]}')$$, '22023', null,
    'groups go one level deep');
select throws_ok($$select public.rule_save(null, '{"name": "Long wait", "trigger": {"type": "call_saved"},
    "actions": [{"type": "wait", "unit": "days", "n": 91}, {"type": "escalate"}]}')$$, '22023', null, 'a wait is at most 90 days');
select throws_ok($$select public.rule_save(null, '{"name": "Wait last", "status": "active", "trigger": {"type": "call_saved"},
    "actions": [{"type": "escalate"}, {"type": "wait", "unit": "hours", "n": 2}]}')$$, '22023', null,
    'a rule that is on needs an action after its wait');
select throws_ok($$select public.rule_save(null, '{"name": "Wait in branch", "trigger": {"type": "call_saved"},
    "actions": [{"type": "branch", "conditions": [{"type": "rating", "values": ["hot"]}],
                 "then": [{"type": "wait", "unit": "hours", "n": 2}]}]}')$$, '22023', null, 'a branch cannot hold a wait');
select is(public.rule_test(jsonb_build_object('trigger', jsonb_build_object('type', 'call_saved'), 'actions', jsonb_build_array(
        jsonb_build_object('type', 'wait', 'unit', 'days', 'n', 2),
        jsonb_build_object('type', 'branch', 'conditions', jsonb_build_array(jsonb_build_object('type', 'rating', 'values', jsonb_build_array('hot'))),
            'then', jsonb_build_array(jsonb_build_object('type', 'escalate')),
            'else', jsonb_build_array(jsonb_build_object('type', 'tag_remove', 'tag_id', '7a900000-0000-4000-8000-000000000001'))))),
        (select id from k where name = 'cold')) -> 'steps' -> 1 ->> 'code', 'no', 'the test says which side the branch takes');

-- Tag now, wait 2 days, then a hot lead gets a call in 2 hours and the others lose the tag.
insert into k select 'r', (public.rule_save(null, jsonb_build_object('name', 'Late follow-up', 'status', 'active',
    'trigger', jsonb_build_object('type', 'call_saved', 'outcome', 'no_answer'),
    'actions', jsonb_build_array(
        jsonb_build_object('type', 'tag_add', 'tag_id', '7a900000-0000-4000-8000-000000000001'),
        jsonb_build_object('type', 'wait', 'unit', 'days', 'n', 2),
        jsonb_build_object('type', 'branch', 'conditions', jsonb_build_array(jsonb_build_object('type', 'rating', 'values', jsonb_build_array('hot'))),
            'then', jsonb_build_array(jsonb_build_object('type', 'next_call', 'unit', 'hours', 'n', 2)),
            'else', jsonb_build_array(jsonb_build_object('type', 'tag_remove', 'tag_id', '7a900000-0000-4000-8000-000000000001')))))) ->> 'id')::uuid;

select pg_temp.as_user('c');
select public.log_call((select id from k where name = 'hot'), 'no_answer');
select public.log_call((select id from k where name = 'cold'), 'no_answer');
reset role;
select set_config('request.jwt.claims', '', true);
select private.rule_tick();
select is((select count(*)::int from public.lead_tags where tag_id = '7a900000-0000-4000-8000-000000000001'), 2,
    'the steps before the wait run at once');
select is((select count(*)::int from public.rule_queue where rule_id = (select id from k where name = 'r') and status = 'queued'
    and step = 2 and run_after between now() + interval '47 hours' and now() + interval '49 hours'), 2,
    'the rest waits 2 days in the queue');
select is((select steps -> 1 ->> 'type' from public.rule_runs where lead_id = (select id from k where name = 'hot') order by id desc limit 1),
    'wait', 'the run history shows the wait');

update public.rule_queue set run_after = now() where rule_id = (select id from k where name = 'r') and status = 'queued';
select is(private.rule_tick(), 2, 'the worker carries on after the wait');
select ok((select next_follow_up_at from public.leads where id = (select id from k where name = 'hot'))
    between now() + interval '119 minutes' and now() + interval '121 minutes', 'the hot lead takes the yes side');
select ok(not exists (select 1 from public.lead_tags where lead_id = (select id from k where name = 'cold')),
    'the cold lead takes the other side');

-- Turning the rule off drops runs still waiting.
set local role authenticated;
select pg_temp.as_user('c');
select public.log_call((select id from k where name = 'warm'), 'no_answer');
reset role;
select set_config('request.jwt.claims', '', true);
select private.rule_tick();
set local role authenticated;
select pg_temp.as_user('a');
select public.rule_set_status((select id from k where name = 'r'), false);
reset role;
select is((select count(*)::int from public.rule_queue where rule_id = (select id from k where name = 'r') and status = 'queued'), 0,
    'turning the rule off drops the waiting runs');

select * from finish();
rollback;
