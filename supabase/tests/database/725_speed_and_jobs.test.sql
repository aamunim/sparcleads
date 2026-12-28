-- Who sees a lead is asked once per query, a job goes on when one institution fails, cut-short AI answers count (D396).
begin;
create extension if not exists pgtap with schema extensions;
select plan(19);

insert into auth.users (id, email) select (x || '0000000-0000-4000-8000-00000000000' || x)::uuid, x || '@test.invalid' from unnest(array['a', 'c', 'd', 'f']) x;
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'), ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor'),
    ('22222222-2222-4222-8222-222222222222', 'f0000000-0000-4000-8000-00000000000f', 'owner');
insert into public.session_context (session_id, user_id, institution_id)
select ('5e550000-0000-4000-8000-00000000000' || left(user_id::text, 1))::uuid, user_id, institution_id from public.memberships;
insert into public.app_settings (institution_id, key, value)
select id, 'assignment', private.setting(id, 'assignment') || '{"enabled": true, "visibility": "assigned", "see_unassigned": false}' from public.institutions
on conflict (institution_id, key) do update set value = excluded.value;

create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;

set local role authenticated;
select pg_temp.as_user('c');
select lives_ok($$select public.create_lead('{"name": "Of C", "phone": "01300000001"}')$$, 'a lead of c');
select pg_temp.as_user('d');
select lives_ok($$select public.create_lead('{"name": "Of D", "phone": "01300000002"}')$$, 'a lead of d');
select pg_temp.as_user('f');
select lives_ok($$select public.create_lead('{"name": "Of F", "phone": "01300000003"}')$$, 'a lead of another institution');

-- the same people see the same leads
select pg_temp.as_user('c');
select is(array(select name from public.leads), array['Of C'], 'a counsellor sees the own lead only');
select pg_temp.as_user('a');
select is(array(select name from public.leads order by name), array['Of C', 'Of D'], 'an admin sees every lead of the institution, none of another');
select pg_temp.as_user('f');
select is(array(select name from public.leads), array['Of F'], 'and the other institution its own');
reset role;
select pg_temp.as_user('c');
select is(array(select l.name from public.leads l where public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids,
    l.deleted_at, l.merged_into, l.banked_at, l.branch_id) and l.institution_id = '11111111-1111-4111-8111-111111111111'),
    array['Of C'], 'the question about one lead gives the same answer');
select set_config('request.jwt.claims', '', true);
update public.memberships set scope = jsonb_build_object('course_ids', jsonb_build_array(gen_random_uuid()))
where user_id = 'c0000000-0000-4000-8000-00000000000c';
select pg_temp.as_user('c');
select ok(not private.lead_sees(private.lead_view('11111111-1111-4111-8111-111111111111'), '11111111-1111-4111-8111-111111111111',
    'c0000000-0000-4000-8000-00000000000c', null, array[gen_random_uuid()], null, null, null, null), 'a course outside the scope stays closed');
select ok(not private.lead_sees(private.lead_view('11111111-1111-4111-8111-111111111111'), '22222222-2222-4222-8222-222222222222',
    'c0000000-0000-4000-8000-00000000000c', null, '{}', null, null, null, null), 'nor is a lead of another institution');
select ok(not has_schema_privilege('authenticated', 'private', 'usage'), 'the private schema stays closed');
select ok('jit=off' = any ((select rolconfig from pg_roles where rolname = 'authenticated')::text[]), 'big reports are not compiled first');

select set_config('request.jwt.claims', '', true);
-- one institution whose notices fail: the others still get theirs
create function pg_temp.broken() returns trigger language plpgsql as $$
begin
    if new.institution_id = '11111111-1111-4111-8111-111111111111' then
        raise exception 'broken on purpose';
    end if;
    return new;
end $$;
create trigger broken before insert on public.notifications for each row execute function pg_temp.broken();
insert into public.lead_visits (institution_id, lead_id, planned_at, created_by)
select institution_id, id, now() + interval '30 minutes', created_by from public.leads;
select lives_ok('select private.visit_reminders_tick()', 'the job does not stop');
select is((select count(*) from public.notifications where kind = 'visit' and institution_id = '22222222-2222-4222-8222-222222222222'
    and dedupe like 'visit-1h:%'), 1::bigint, 'the other institution is reminded');
select is(array(select tenant_id || ' ' || error from private.tick_errors where tick = 'visit_reminders_tick'),
    array['11111111-1111-4111-8111-111111111111 broken on purpose'], 'whose failed, and why, is written down');
select ok((select times >= 2 from private.tick_errors where tick = 'visit_reminders_tick'), 'one line, with a count');
drop trigger broken on public.notifications;

-- the tokens of an answer that was cut short
select public.ai_worker_usage('11111111-1111-4111-8111-111111111111', 'sms', 'claude', 'claude-sonnet-5-5', 1000, 1000, 0, 0, true);
select is((select runs from public.ai_usage_daily), 0, 'it is no answer');
select ok((select cost_usd > 0 from public.ai_usage_daily), 'but its cost is counted');
select public.ai_worker_usage('11111111-1111-4111-8111-111111111111', 'sms', 'claude', 'claude-sonnet-5-5', 1000, 1000);
select is((select runs from public.ai_usage_daily), 1, 'a whole answer is one');

-- days until "not now" are the institution's days
set local session_replication_role = replica;
update public.leads set created_at = '2026-05-10 17:00+00', lost_at = '2026-05-10 19:00+00',
    lost_reason_id = (select id from public.lost_reasons where institution_id = '11111111-1111-4111-8111-111111111111' limit 1)
where name = 'Of C';
set local session_replication_role = origin;
select pg_temp.as_user('a');
select is((select b.days_open from private.not_now_base('11111111-1111-4111-8111-111111111111', '2026-05-11', '2026-05-11') b), 1,
    'eleven at night to one o''clock is the next day');
select * from finish();
rollback;
