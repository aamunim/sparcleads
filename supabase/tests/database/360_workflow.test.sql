-- Confirmation steps (spec §3.6, §3.8, §3.11–3.12): presets, requirements, undo order, IDs, the ready
-- notice, bulk, placement, reset on cancel, and admitting a Not Now lead.
begin;
create extension if not exists pgtap with schema extensions;
select plan(30);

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

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create function pg_temp.lead(p text) returns public.leads language sql as $$ select * from public.leads where id = pg_temp.s(p) $$;
grant execute on function pg_temp.lead(text) to authenticated;

reset role;
insert into public.courses (institution_id, name) values ('11111111-1111-4111-8111-111111111111', 'BBA'),
    ('11111111-1111-4111-8111-111111111111', 'BSS');
insert into k select 'course', id from public.courses where name = 'BBA';
insert into k select 'bss', id from public.courses where name = 'BSS';
insert into public.course_fees (institution_id, course_id, name, amount) values
    ('11111111-1111-4111-8111-111111111111', (select id from k where name = 'course'), 'Admission fee', 5000);
insert into public.batches (institution_id, course_id, name) values
    ('11111111-1111-4111-8111-111111111111', (select id from k where name = 'course'), 'Jan 2027'),
    ('11111111-1111-4111-8111-111111111111', (select id from k where name = 'bss'), 'Feb 2027');
insert into k select 'batch', id from public.batches where name = 'Jan 2027';
insert into k select 'bss_batch', id from public.batches where name = 'Feb 2027';
set local role authenticated;

-- the NU preset: Submitted Online (NU ID) → Received (admission fee paid)
select pg_temp.as_user('a');
select lives_ok($$select public.workflow_use_preset('nu')$$, 'the NU preset');
select lives_ok($$select public.set_course_admission_fee(pg_temp.s('course'), 1000)$$, 'BBA admission fee ৳1,000');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000041"}', array[pg_temp.s('course')]));
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01300000042"}', array[pg_temp.s('course')]));
select lives_ok($$select public.mark_admitted(pg_temp.s('l1'), pg_temp.s('course'), pg_temp.s('batch'))$$, 'admitted');
select is((pg_temp.lead('l1')).wf_next, 'submitted', 'the next step is Submitted Online');
select ok(not (pg_temp.lead('l1')).wf_next_ready, 'not ready: no NU ID');
select is(jsonb_array_length(public.workflow_card(pg_temp.s('l1')) -> 'steps'), 2, 'two steps on the card');

select pg_temp.as_user('c');
select throws_ok($$select public.workflow_do(pg_temp.s('l1'), 'submitted', null, '{"nu_admission_id": "NU-1"}')$$, '42501',
    'The Admission Officer does these steps.', 'only the officer');

select pg_temp.as_user('a');
select throws_ok($$select public.workflow_do(pg_temp.s('l1'), 'submitted')$$, '55000', 'The NU Admission ID is needed.',
    'the NU ID is needed');
select throws_ok($$select public.workflow_do(pg_temp.s('l1'), 'received')$$, '55000', '"Submitted Online" first.',
    'in order');
select lives_ok($$select public.workflow_do(pg_temp.s('l1'), 'submitted', 'from the NU site', '{"nu_admission_id": "NU-1"}')$$,
    'submitted with the NU ID');
select is((pg_temp.lead('l1')).wf_next, 'received', 'next: Received');
select throws_ok($$select public.workflow_do(pg_temp.s('l1'), 'received')$$, '55000',
    'The admission fee is ৳1000.00 (paid ৳0.00): ৳1000.00 more is needed.', 'the money gate');
select throws_ok($$select public.set_external_id(pg_temp.s('l1'), 'nu_admission_id', null)$$, '55000',
    'Undo "Submitted Online" first.', 'the ID stays while a step needs it');

-- unique NU IDs
select lives_ok($$select public.mark_admitted(pg_temp.s('l2'), pg_temp.s('course'), pg_temp.s('batch'))$$, 'second admitted');
select throws_ok($$select public.set_external_id(pg_temp.s('l2'), 'nu_admission_id', 'nu-1')$$, '23505',
    'This NU Admission ID is already given to Rahim.', 'NU IDs are unique (any case)');

-- paying makes Received ready, and the officer… is the payer, so nobody else to tell here; the flag flips
select lives_ok($$select public.record_payment(pg_temp.s('l1'), '{"amount": 1000, "method": "Cash"}')$$, 'admission fee paid');
select ok((pg_temp.lead('l1')).wf_next_ready, 'Received is ready');
select is((public.workflow_bulk(array[pg_temp.s('l1'), pg_temp.s('l2')], 'received', true) ->> 'ready')::int, 1, 'bulk dry run: one ready');
select is(public.workflow_bulk(array[pg_temp.s('l1'), pg_temp.s('l2')], 'received', true) -> 'blocked' ->> 'previous_step', '1',
    'bulk dry run: one not submitted');
select lives_ok($$select public.workflow_bulk(array[pg_temp.s('l1'), pg_temp.s('l2')], 'received', false)$$, 'bulk apply');
select ok((pg_temp.lead('l1')).wf_confirmed_at is not null, 'all steps done: Admission confirmed');

-- undo: reverse order, with a reason
select throws_ok($$select public.workflow_undo(pg_temp.s('l1'), 'submitted', 'x')$$, '55000', 'Undo "Received by the institution" first.',
    'reverse order only');
select throws_ok($$select public.workflow_undo(pg_temp.s('l1'), 'received', '')$$, '22023', 'Please write why.', 'a reason');
select lives_ok($$select public.workflow_undo(pg_temp.s('l1'), 'received', 'Marked by mistake')$$, 'undone');
select ok((pg_temp.lead('l1')).wf_confirmed_at is null and (pg_temp.lead('l1')).wf_next = 'received', 'back to Received');

-- placement and cancel
select lives_ok($$select public.set_admission_placement(pg_temp.s('l2'), pg_temp.s('bss'), pg_temp.s('bss_batch'))$$, 'moved to BSS');
select is((pg_temp.lead('l2')).admitted_course_id, pg_temp.s('bss'), 'the course changed');
select lives_ok($$select public.cancel_admission(pg_temp.s('l1'), 'Left')$$, 'cancelled');
select is((select count(*)::int from public.lead_workflow_steps where lead_id = pg_temp.s('l1')), 0, 'the steps are cleared');

-- §3.11: a Not Now lead can be admitted directly
insert into k values ('l3', public.create_lead('{"name": "Nila", "phone": "01300000043"}', array[pg_temp.s('course')]));
select public.mark_lost(pg_temp.s('l3'), (select id from public.lost_reasons limit 1), null, null, null, null, null);
select ok((public.mark_admitted(pg_temp.s('l3'), pg_temp.s('course'), pg_temp.s('batch')) ->> 'place') is not null,
    'a Not Now lead is admitted directly');

select * from finish();
rollback;
