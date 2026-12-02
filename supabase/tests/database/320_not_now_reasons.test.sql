-- Not Now reasons analysis: sub-reasons, competitors, the report (spec §2.59).
begin;
create extension if not exists pgtap with schema extensions;
select plan(22);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipa@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', '11111111-1111-4111-8111-111111111111');
update public.profiles set full_name = 'Kamal' where id = 'c0000000-0000-4000-8000-00000000000c';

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


reset role;
insert into k select 'fee', id from public.lost_reasons where institution_id = '11111111-1111-4111-8111-111111111111' and name = 'Fee too high';
insert into k select 'elsewhere', id from public.lost_reasons where institution_id = '11111111-1111-4111-8111-111111111111' and name = 'Admitted elsewhere';
insert into k select 'other', id from public.lost_reasons where institution_id = '11111111-1111-4111-8111-111111111111' and name = 'Other';
set local role authenticated;


-- the admin adds a sub-reason and a competitor
select pg_temp.as_user('a');
select is((select group_key || '/' || asks_competitor from public.lost_reasons where id = pg_temp.s('elsewhere')), 'competitor/true',
    'seeded reasons get their group and rules');
insert into k values ('admission_fee', public.lookup_save('lost_reasons', null,
    jsonb_build_object('name', 'Admission fee', 'parent_id', pg_temp.s('fee'), 'sort_order', 1)));
select throws_ok($$select public.lookup_save('lost_reasons', null, jsonb_build_object('name', 'Deep', 'parent_id', pg_temp.s('admission_fee')))$$,
    '22023', 'A sub-reason must sit under a main reason.', 'two levels at most');
insert into k values ('rival', public.competitor_save(null, '{"name": "City College", "kind": "college", "area": "Mirpur"}'));
select is(public.competitor_save(null, '{"name": "city college "}'), pg_temp.s('rival'), 'the same name again is the same competitor');

select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01711000001"}'));
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01711000002"}'));
insert into k values ('l3', public.create_lead('{"name": "Selim", "phone": "01711000003"}'));
select throws_ok($$select public.competitor_save(null, '{"name": "Other Coaching"}')$$, '42501', null, 'counsellors cannot add competitors');
select throws_ok($$select public.mark_lost(pg_temp.s('l1'), pg_temp.s('admission_fee'))$$, '22023', 'Please choose why.',
    'a sub-reason is not a main reason');
select throws_ok($$select public.mark_lost(pg_temp.s('l1'), pg_temp.s('elsewhere'))$$, '22023', 'Please choose where they went.',
    'admitted elsewhere needs a competitor');
select throws_ok($$select public.mark_lost(pg_temp.s('l1'), pg_temp.s('fee'), null, null, pg_temp.s('fee'))$$, '22023',
    'Please choose more detail.', 'a sub-reason must belong to the reason');
select throws_ok($$select public.mark_lost(pg_temp.s('l1'), pg_temp.s('other'))$$, '22023', 'Please add a note.', 'Other needs a note');
select lives_ok($$select public.mark_lost(pg_temp.s('l1'), pg_temp.s('fee'), null, null, pg_temp.s('admission_fee'))$$, 'fee › admission fee');
select lives_ok($$select public.mark_lost(pg_temp.s('l2'), pg_temp.s('elsewhere'), null, null, null, pg_temp.s('rival'))$$, 'went to City College');
select lives_ok($$select public.mark_lost(pg_temp.s('l3'), pg_temp.s('elsewhere'), null, null, null, null, 'Star Coaching')$$, 'a typed name');
reset role;
select ok(exists (select 1 from public.lead_stage_history where lead_id = pg_temp.s('l2') and note like 'Not Now: % · went to City College'),
    'the history line names the competitor');
set local role authenticated;

select is((select r -> 'total' from public.not_now_report(pg_temp.today(), pg_temp.today()) r), '3'::jsonb, 'three in the report');
select is((select r -> 'reasons' -> 0 ->> 'name' from public.not_now_report(pg_temp.today(), pg_temp.today()) r), 'Admitted elsewhere',
    'the biggest reason first');
select is((select jsonb_array_length(r -> 'competitors') from public.not_now_report(pg_temp.today(), pg_temp.today()) r), 2,
    'a known and a typed competitor');
select is((select r -> 'reasons' -> 1 -> 'subs' -> 0 ->> 'name' from public.not_now_report(pg_temp.today(), pg_temp.today()) r),
    'Admission fee', 'sub-reasons are counted');
select is(jsonb_array_length(public.not_now_leads(pg_temp.today(), pg_temp.today(), pg_temp.s('elsewhere'))), 2, 'drill-down to the leads');
select is((select r -> 'by' -> 0 ->> 'label' from public.not_now_report(pg_temp.today(), pg_temp.today(), 'counsellor') r), 'Kamal',
    'by counsellor');

-- Dipa sees none of Kamal's leads
select pg_temp.as_user('d');
select is((select r -> 'total' from public.not_now_report(pg_temp.today(), pg_temp.today()) r), '0'::jsonb, 'only visible leads count');

-- reopening clears the detail; a reason in use cannot be deleted
select pg_temp.as_user('c');
select public.reopen_lead(pg_temp.s('l2'));
select is((select lost_competitor_id from public.leads where id = pg_temp.s('l2')), null, 'reopen clears the competitor');
select pg_temp.as_user('a');
select throws_ok($$select public.lookup_delete('lost_reasons', pg_temp.s('fee'))$$, '23503', '1 leads use this reason. Switch it off instead.',
    'reasons in use stay');
insert into k values ('rival2', public.competitor_save(null, '{"name": "Town College"}'));
select is(public.competitor_merge(pg_temp.s('rival'), pg_temp.s('rival2')), 0, 'merge (the lead was reopened)');

select * from finish();
rollback;
