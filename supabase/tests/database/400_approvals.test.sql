-- Approval flows and the approvals inbox (§3.14).
begin;
create extension if not exists pgtap with schema extensions;
select plan(26);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('e0000000-0000-4000-8000-00000000000e', 'era@test.invalid'),
    ('f0000000-0000-4000-8000-00000000000f', 'farid@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'e0000000-0000-4000-8000-00000000000e', 'team_leader'),
    ('11111111-1111-4111-8111-111111111111', 'f0000000-0000-4000-8000-00000000000f', 'manager');
insert into public.memberships (institution_id, user_id, role_key, team_lead_id) values
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor', 'e0000000-0000-4000-8000-00000000000e');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000e', 'e0000000-0000-4000-8000-00000000000e', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000f', 'f0000000-0000-4000-8000-00000000000f', '11111111-1111-4111-8111-111111111111');
update public.profiles set full_name = 'Farid' where id = 'f0000000-0000-4000-8000-00000000000f';

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create function pg_temp.req(p text) returns uuid language sql security definer as $$
    select id from public.approval_requests where subject_kind = p order by requested_at desc limit 1 $$;
grant execute on function pg_temp.req(text) to authenticated;

reset role;
insert into public.courses (institution_id, name) values ('11111111-1111-4111-8111-111111111111', 'HSC Science');
insert into k select 'course', id from public.courses where name = 'HSC Science';
insert into public.course_fees (institution_id, course_id, name, amount, sort_order) values
    ('11111111-1111-4111-8111-111111111111', (select id from k where name = 'course'), 'Admission fee', 10000, 1);
insert into k select 'year', id from public.academic_years where institution_id = '11111111-1111-4111-8111-111111111111' and is_current;
set local role authenticated;

-- ---------------------------------------------------------------- the flow
select pg_temp.as_user('c');
select throws_ok($$select public.approval_flow_save('discount', '{"steps": [{"mode": "any", "approvers": [{"type": "manager"}]}]}')$$,
    '42501', 'Only an admin can change approval flows.', 'admins set the flows');
select pg_temp.as_user('a');
select lives_ok($$select public.approval_flow_save('discount', '{"conditions": {"min_percent": 20}, "timeout_hours": 24, "steps": [
    {"mode": "any", "approvers": [{"type": "manager"}]},
    {"mode": "all", "approvers": [{"type": "role", "key": "admin"}, {"type": "role", "key": "manager"}]}]}')$$, 'a two-step flow');
select throws_ok($$select public.approval_flow_save('refund', '{"steps": [{"mode": "any", "approvers": [{"type": "role", "key": "ghost"}]}]}')$$,
    '22023', 'Unknown approver.', 'approvers must exist');

-- ---------------------------------------------------------------- a discount over 20% waits for the flow
select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000081"}', array[pg_temp.s('course')]));
insert into k values ('n1', public.start_negotiation(pg_temp.s('l1'), pg_temp.s('course')));
select ok(public.request_discount(pg_temp.s('n1'), '{"kind": "percent", "value": 25, "reason": "Sibling"}') ->> 'approval_request_id' is not null,
    'over 20%: a request is opened');
select is((select status from public.fee_discounts where lead_id = pg_temp.s('l1')), 'pending', 'the discount is not applied yet');
select is((select fee_discount from public.leads where id = pg_temp.s('l1')), 0.00, 'nothing off the fee yet');
select throws_ok($$select public.approval_decide(pg_temp.req('discount'), true)$$, '42501',
    'You can''t approve your own request.', 'not your own request');

select pg_temp.as_user('a');
select throws_ok($$select public.decide_discount((select subject_id from public.approval_requests where id = pg_temp.req('discount')), true)$$,
    '55000', 'This discount follows an approval flow. Answer it in Approvals.', 'the old discount answer is closed for it');

-- step 1: only the counsellor's team lead
select pg_temp.as_user('f');
select is(jsonb_array_length(public.approvals_inbox() -> 'rows'), 0, 'the manager waits for step 2');
select pg_temp.as_user('e');
select is(public.approvals_to_answer(), 1, 'the team lead has it');
select throws_ok($$select public.approval_decide(pg_temp.req('discount'), false, 'no')$$, '22023',
    'Please write why (at least 3 letters).', 'a rejection needs a reason');
select is(public.approval_decide(pg_temp.req('discount'), true) ->> 'step', '1', 'step 1 approved');

-- step 2: all of admin and manager
reset role;
select is((select count(*)::int from public.notifications where user_id = 'f0000000-0000-4000-8000-00000000000f' and kind = 'approval_requested'), 1,
    'the manager is told only now');
set local role authenticated;
select pg_temp.as_user('a');
select is(public.approval_decide(pg_temp.req('discount'), true) ->> 'status', 'pending', 'one of two');
select pg_temp.as_user('f');
select is(public.approval_decide(pg_temp.req('discount'), true) ->> 'status', 'approved', 'both: approved');
select is((select status from public.fee_discounts where lead_id = pg_temp.s('l1')), 'approved', 'the discount is applied');
select pg_temp.as_user('e');
select throws_ok($$select public.approval_decide(pg_temp.req('discount'), true)$$, '55000', 'Already decided by Farid.',
    'a late answer is told who decided');
select pg_temp.as_user('c');
select is((select count(*)::int from public.lead_activity where lead_id = pg_temp.s('l1') and action in ('approval_requested', 'approval_approved')), 2,
    'the lead''s timeline has the request and the approval');

-- a small discount keeps the usual limits
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01300000082"}', array[pg_temp.s('course')]));
insert into k values ('n2', public.start_negotiation(pg_temp.s('l2'), pg_temp.s('course')));
select is(public.request_discount(pg_temp.s('n2'), '{"kind": "amount", "value": 100, "reason": "Sibling"}') ->> 'approval_request_id', null,
    'under 20%: no flow');

-- ---------------------------------------------------------------- reopening a closed year
select pg_temp.as_user('a');
select lives_ok($$select public.approval_flow_save('year_reopen', '{"timeout_hours": 1, "steps": [{"mode": "any", "approvers": [{"type": "role", "key": "manager"}]}]}')$$,
    'reopening needs the manager');
reset role;
update public.academic_years set status = 'closed' where id = (select id from k where name = 'year');
set local role authenticated;
select public.academic_year_save(pg_temp.s('year'), (select to_jsonb(y) - 'id' - 'institution_id' || '{"status": "open"}'
    from public.academic_years y where y.id = pg_temp.s('year')));
select is((select status from public.academic_years where id = pg_temp.s('year')), 'closed', 'still closed while it waits');

-- no answer in time: escalates to the admins once, then expires
reset role;
update public.approval_requests set step_started_at = now() - interval '2 hours' where id = (select pg_temp.req('year_reopen'));
select private.approvals_tick();
select ok((select escalated from public.approval_requests where id = pg_temp.req('year_reopen')), 'escalated');
select private.approvals_tick();
select is((select status from public.approval_requests where id = pg_temp.req('year_reopen')), 'pending', 'once only');
update public.approval_requests set step_started_at = now() - interval '2 hours' where id = (select pg_temp.req('year_reopen'));
select private.approvals_tick();
select is((select status from public.approval_requests where id = pg_temp.req('year_reopen')), 'expired', 'then it expires');
set local role authenticated;

-- asked again; the manager (who can't manage years) approves and the year opens
select pg_temp.as_user('a');
select public.academic_year_save(pg_temp.s('year'), (select to_jsonb(y) - 'id' - 'institution_id' || '{"status": "open"}'
    from public.academic_years y where y.id = pg_temp.s('year')));
select pg_temp.as_user('f');
select is(public.approval_decide(pg_temp.req('year_reopen'), true) ->> 'status', 'approved', 'approved');
select is((select status from public.academic_years where id = pg_temp.s('year')), 'open', 'the year is open again');

select * from finish();
rollback;
