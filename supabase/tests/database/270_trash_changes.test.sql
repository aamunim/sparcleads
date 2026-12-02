-- Deleted leads with restore, and the change log (spec §2.21 additions, §2.22).
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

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

-- Kamal and Dipa each add a lead
select pg_temp.as_user('c');
set local role authenticated;
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01711000001"}'));
select pg_temp.as_user('d');
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01711000002"}'));

-- the change log is not for counsellors
select pg_temp.as_user('c');
select throws_ok($$select public.activity_feed(pg_temp.today(), pg_temp.today())$$, '42501',
    'Only admins and Team Leads can see the change log. (Settings → Team activity)', 'counsellors are refused');
select throws_ok($$select public.deleted_leads()$$, '42501', null, 'and cannot see deleted leads');

-- admins: the feed, chips, person and search
select pg_temp.as_user('a');
select is(jsonb_array_length(public.activity_feed(pg_temp.today(), pg_temp.today())), 2, 'two lines today');
select is((public.activity_counts(pg_temp.today(), pg_temp.today())) ->> 'added', '2', 'the Added chip counts them');
select is(jsonb_array_length(public.activity_feed(pg_temp.today(), pg_temp.today(), 'c0000000-0000-4000-8000-00000000000c')), 1,
    'filtered by person');
select is((public.activity_feed(pg_temp.today(), pg_temp.today(), null, null, 'karim')) -> 0 ->> 'lead', 'Karim', 'search by lead name');
select is(jsonb_array_length(public.activity_feed(pg_temp.today(), pg_temp.today(), null, array['visit'])), 0, 'filtered by chip');
select is(jsonb_array_length(public.activity_feed(pg_temp.today() - 7, pg_temp.today() - 1)), 0, 'another period');
-- paging by (created_at, id)
select is(jsonb_array_length(public.activity_feed(pg_temp.today(), pg_temp.today(), null, null, null,
    ((public.activity_feed(pg_temp.today(), pg_temp.today())) -> 0 ->> 'at')::timestamptz,
    ((public.activity_feed(pg_temp.today(), pg_temp.today())) -> 0 ->> 'id')::bigint)), 1, 'the next page starts after the last line');

-- deleted leads and restore
select public.delete_leads(array[pg_temp.s('l1'), pg_temp.s('l2')]);
select is(jsonb_array_length(public.deleted_leads()), 2, 'both are in Deleted leads');
select is((public.deleted_leads('rah')) -> 0 ->> 'name', 'Rahim', 'search by name');
reset role;
update public.memberships set status = 'deactivated' where user_id = 'd0000000-0000-4000-8000-00000000000d';
set local role authenticated;
select is(public.restore_leads(array[pg_temp.s('l1'), pg_temp.s('l2')]), '{"restored": 2, "unassigned": 1}'::jsonb,
    'restored; the inactive owner''s lead comes back unassigned');
select is((select assigned_to from public.leads where id = pg_temp.s('l2')), null, 'Karim is unassigned');
select is(jsonb_array_length(public.deleted_leads()), 0, 'nothing left in Deleted leads');

select * from finish();
rollback;
