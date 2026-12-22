-- What a stage asks before a lead enters it (D303): move_lead_stage blocks, leads.edit_all may skip with a note.
begin;
create extension if not exists pgtap with schema extensions;
select plan(13);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'owner@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111');
insert into public.leads (id, institution_id, name, phone, stage_id, assigned_to) values
    ('1ead0000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Rahim Uddin', '01300000151',
     (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new'),
     'a0000000-0000-4000-8000-00000000000a');
insert into public.pipeline_stages (id, institution_id, key, name, kind, sort_order) values
    ('57a90000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 's_ready', 'Ready', 'open', 40);
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true)
$$;

select pg_temp.as_user('b');
set local role authenticated;
select throws_ok($$select public.lookup_save('pipeline_stages', '57a90000-0000-4000-8000-000000000001',
    '{"requirements": [{"type": "fee"}]}')$$, '22023', null, 'only the known kinds');
select lives_ok($$select public.lookup_save('pipeline_stages', '57a90000-0000-4000-8000-000000000001',
    '{"requirements": [{"type": "field", "field": "email"}, {"type": "visit"}], "stale_days": 3}')$$, 'an admin sets them');

select pg_temp.as_user('a');
select is(public.stage_check('1ead0000-0000-4000-8000-000000000001', '57a90000-0000-4000-8000-000000000001'),
    '{"missing": ["an email", "a campus visit"], "can_override": false}'::jsonb, 'what is missing');
select throws_ok($$select public.move_lead_stage('1ead0000-0000-4000-8000-000000000001', '57a90000-0000-4000-8000-000000000001')$$,
    '55000', 'Before "Ready": still needed: an email, a campus visit.', 'the move is blocked');
select throws_ok($$select public.move_lead_stage('1ead0000-0000-4000-8000-000000000001', '57a90000-0000-4000-8000-000000000001',
    'please', null, true)$$, '42501', null, 'a counsellor cannot skip');

select pg_temp.as_user('b');
select throws_ok($$select public.move_lead_stage('1ead0000-0000-4000-8000-000000000001', '57a90000-0000-4000-8000-000000000001',
    null, null, true)$$, '22023', null, 'skipping needs a note');
select lives_ok($$select public.move_lead_stage('1ead0000-0000-4000-8000-000000000001', '57a90000-0000-4000-8000-000000000001',
    'came by yesterday', null, true)$$, 'an owner may skip');
reset role;
select is((select count(*)::int from public.lead_activity
           where lead_id = '1ead0000-0000-4000-8000-000000000001' and action = 'requirements_skipped'), 1, 'and it is recorded');

-- a paper and an own field
insert into public.admission_papers (id, institution_id, name) values
    ('9a9e0000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Birth certificate');
insert into public.custom_field_defs (institution_id, entity, key, type, label_en, label_bn) values
    ('11111111-1111-4111-8111-111111111111', 'lead', 'blood_group', 'text', 'Blood group', 'রক্তের গ্রুপ');
update public.pipeline_stages set requirements = '[{"type": "paper", "paper_id": "9a9e0000-0000-4000-8000-000000000001"},
    {"type": "field", "field": "custom:blood_group"}]' where id = '57a90000-0000-4000-8000-000000000001';
select pg_temp.as_user('a');
set local role authenticated;
select is(public.stage_check('1ead0000-0000-4000-8000-000000000001', '57a90000-0000-4000-8000-000000000001') -> 'missing',
    '["Birth certificate", "Blood group"]'::jsonb, 'papers and own fields');
reset role;
update public.custom_field_defs set archived_at = now() where key = 'blood_group';
insert into public.lead_papers (institution_id, lead_id, paper_id, status)
values ('11111111-1111-4111-8111-111111111111', '1ead0000-0000-4000-8000-000000000001', '9a9e0000-0000-4000-8000-000000000001', 'received');
set local role authenticated;
select is(public.stage_check('1ead0000-0000-4000-8000-000000000001', '57a90000-0000-4000-8000-000000000001') -> 'missing',
    '[]'::jsonb, 'a ticked paper counts; an archived field asks nothing');
reset role;
update public.pipeline_stages set requirements = '[{"type": "field", "field": "email"}, {"type": "visit"}]'
where id = '57a90000-0000-4000-8000-000000000001';

-- once the lead has them, anyone on the lead may move it
update public.leads set stage_id = (select id from public.pipeline_stages
    where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new'), email = 'rahim@test.invalid'
where id = '1ead0000-0000-4000-8000-000000000001';
insert into public.lead_visits (institution_id, lead_id, status, visited_at)
values ('11111111-1111-4111-8111-111111111111', '1ead0000-0000-4000-8000-000000000001', 'visited', now());
select pg_temp.as_user('a');
set local role authenticated;
select lives_ok($$select public.move_lead_stage('1ead0000-0000-4000-8000-000000000001', '57a90000-0000-4000-8000-000000000001')$$,
    'nothing is missing now');
reset role;
select throws_ok($$update public.pipeline_stages set requirements = '[{"type": "visit"}]'
    where institution_id = '11111111-1111-4111-8111-111111111111' and kind = 'lost'$$, '22023', null, 'closing stages ask nothing');
select throws_ok($$insert into public.pipeline_stages (institution_id, key, name, kind)
    select '11111111-1111-4111-8111-111111111111', 's_x' || g, 'X ' || g, 'open' from generate_series(1, 40) g$$,
    '22023', null, 'at most 30 open stages');

select * from finish();
rollback;
