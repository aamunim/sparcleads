-- Speed to lead waits for the event (D358): a lead met at a fair is told about two hours after the end, or when its
-- planned first call is late; other leads as before.
begin;
create extension if not exists pgtap with schema extensions;
select plan(6);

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

-- Karim was met at a fair that is still on; Rahim came by himself
insert into public.events (id, institution_id, name, start_at, end_at, code, created_by) values
    ('e1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Fair', now() - interval '2 hours',
     now() + interval '3 hours', 'ABCDEFGH', null);
create function pg_temp.fair(p_end timestamptz, p_closed timestamptz default null) returns void language plpgsql as $$
begin
    set local session_replication_role = replica;
    update public.leads set event_id = 'e1000000-0000-4000-8000-000000000001' where id = (select id from k where name = 'l2');
    update public.events set start_at = p_end - interval '5 hours', end_at = p_end, closed_at = p_closed;
    set local session_replication_role = origin;
end $$;
create function pg_temp.told(p text) returns boolean language sql as $$
    select exists (select 1 from public.lead_speed_alerts where lead_id = (select id from k where name = p) and step = 'owner') $$;

select pg_temp.age(now() - interval '1 hour');
select pg_temp.fair(now() + interval '3 hours');
select private.speed_to_lead_tick();
select is(pg_temp.told('l1'), true, 'a lead from elsewhere: as before');
select is(pg_temp.told('l2'), false, 'a visitor during the fair: nothing');
select pg_temp.fair(now() - interval '2 hours');
select private.speed_to_lead_tick();
select is(pg_temp.told('l2'), false, 'nor in the first two hours after it');
insert into public.follow_ups (institution_id, lead_id, due_at)
select '11111111-1111-4111-8111-111111111111', id, now() + interval '1 hour' from k where name = 'l2';
select pg_temp.fair(now() - interval '4 hours');
select private.speed_to_lead_tick();
select is(pg_temp.told('l2'), false, 'nor before the planned first call');
update public.follow_ups set due_at = now() - interval '20 minutes';
select private.speed_to_lead_tick();
select is(pg_temp.told('l2'), true, 'told when that call is late');
delete from public.lead_speed_alerts;
delete from public.follow_ups;
select pg_temp.fair(now() + interval '3 hours', now() - interval '3 hours');
select private.speed_to_lead_tick();
select is(pg_temp.told('l2'), true, 'an event closed early counts from the closing');

select * from finish();
rollback;
