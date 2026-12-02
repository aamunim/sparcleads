-- Speed to lead and the admin_auto notice (spec §2.15.3 and review additions).
begin;
create extension if not exists pgtap with schema extensions;
select plan(10);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bina@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipa@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'team_leader'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor');
update public.memberships set team_lead_id = 'b0000000-0000-4000-8000-00000000000b'
where user_id = 'c0000000-0000-4000-8000-00000000000c';
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
update public.profiles set full_name = 'Dipa' where id = 'd0000000-0000-4000-8000-00000000000d';

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01711000001"}'));
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01711000002"}'));
reset role;
select set_config('request.jwt.claims', '', true);
-- backdate the leads (triggers keep created_at fixed)
create function pg_temp.age(p_at timestamptz) returns void language plpgsql as $$
begin
    set local session_replication_role = replica;
    update public.leads set created_at = p_at where institution_id = '11111111-1111-4111-8111-111111111111';
    set local session_replication_role = origin;
end $$;
create function pg_temp.n(p_user text) returns int language sql as $$
    select count(*)::int from public.notifications where kind = 'speed_to_lead' and user_id::text like p_user || '%' $$;

-- Karim got a call
insert into public.call_logs (institution_id, lead_id, user_id, outcome)
select '11111111-1111-4111-8111-111111111111', id, 'c0000000-0000-4000-8000-00000000000c', 'no_answer' from k where name = 'l2';

-- too new: nothing yet
select private.speed_to_lead_tick();
select is(pg_temp.n('c'), 0, 'nothing before 15 minutes');

-- after 20 minutes: the owner
select pg_temp.age(now() - interval '20 minutes');
select private.speed_to_lead_tick();
select is(pg_temp.n('c'), 1, 'the owner hears after 15 minutes');
select is((select (data ->> 'lead_id')::uuid from public.notifications where kind = 'speed_to_lead'
           and user_id = 'c0000000-0000-4000-8000-00000000000c'), (select id from k where name = 'l1'), 'only the lead with no call');
select private.speed_to_lead_tick();
select is(pg_temp.n('c'), 1, 'each step once per lead');
select is(pg_temp.n('b'), 0, 'not the Team Lead yet');

-- after 5 hours: the Team Lead; after 25 hours: admins
select pg_temp.age(now() - interval '5 hours');
select private.speed_to_lead_tick();
select is(pg_temp.n('b'), 1, 'the Team Lead hears after 4 hours');
select is(pg_temp.n('a'), 0, 'not admins yet');
select pg_temp.age(now() - interval '25 hours');
select private.speed_to_lead_tick();
select is(pg_temp.n('a'), 1, 'admins hear after 24 hours');

-- "Leads added by admins go to" someone no longer active
insert into public.app_settings (institution_id, key, value)
values ('11111111-1111-4111-8111-111111111111', 'assignment',
        '{"enabled": true, "admin_auto": true, "admin_auto_user_id": "d0000000-0000-4000-8000-00000000000d"}');
update public.memberships set status = 'deactivated' where user_id = 'd0000000-0000-4000-8000-00000000000d';
select private.speed_to_lead_tick();
select private.speed_to_lead_tick();
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-4000-8000-00000000000a'
           and dedupe like 'admin_auto_gone:%' and title like '%Dipa%'), 1, 'admins hear once a day about the missing person');
select is((select count(*)::int from public.lead_speed_alerts), 3, 'three steps recorded for the one lead');

select * from finish();
rollback;
