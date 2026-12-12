-- Settings → Rules, first part (D231): office minutes, speed to lead in working hours, the scoring
-- screen and its preview, days without contact per stage.
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
update public.institutions set time_zone = 'Asia/Dhaka' where id = '11111111-1111-4111-8111-111111111111';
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
create function pg_temp.age(p_at timestamptz) returns void language plpgsql as $$
begin
    set local session_replication_role = replica;
    update public.leads set created_at = p_at where institution_id = '11111111-1111-4111-8111-111111111111';
    set local session_replication_role = origin;
end $$;
create function pg_temp.n(p_kind text) returns int language sql as $$
    select count(*)::int from public.notifications where kind = p_kind and user_id = 'c0000000-0000-4000-8000-00000000000c' $$;

-- Office: Saturday to Thursday (Friday off), 09:00–18:00. 2026-12-10 is a Thursday.
insert into public.app_settings (institution_id, key, value) values ('11111111-1111-4111-8111-111111111111', 'office_calendar',
    '{"working_days": [1, 2, 3, 4, 6, 7], "opens": "09:00", "closes": "18:00"}');
select is(private.working_minutes('11111111-1111-4111-8111-111111111111', '2026-12-10 08:00+06', '2026-12-10 10:30+06'), 90,
    'office minutes start when the office opens');
select is(private.working_minutes('11111111-1111-4111-8111-111111111111', '2026-12-10 17:00+06', '2026-12-12 10:00+06'), 120,
    'Friday off is skipped');
insert into public.holidays (institution_id, name, start_date, end_date) values
    ('11111111-1111-4111-8111-111111111111', 'Victory Day', '2026-12-12', '2026-12-12');
select is(private.working_minutes('11111111-1111-4111-8111-111111111111', '2026-12-10 17:00+06', '2026-12-12 10:00+06'), 60,
    'a closed holiday is skipped too');

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
set local role authenticated;
select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000611"}'));
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01300000612"}'));
select throws_ok($$select public.score_settings()$$, '42501', null, 'a counsellor cannot open the scoring screen');
reset role;
select set_config('request.jwt.claims', '', true);

-- Speed to lead in office hours: closed for the last ten days, so 20 minutes count as none.
insert into public.holidays (institution_id, name, start_date, end_date) values
    ('11111111-1111-4111-8111-111111111111', 'Closed', (now() at time zone 'Asia/Dhaka')::date - 9, (now() at time zone 'Asia/Dhaka')::date);
insert into public.app_settings (institution_id, key, value) values ('11111111-1111-4111-8111-111111111111', 'speed_to_lead',
    '{"enabled": true, "minutes": 15, "working_hours_only": true}');
select pg_temp.age(now() - interval '20 minutes');
select private.speed_to_lead_tick();
select is(pg_temp.n('speed_to_lead'), 0, 'in working hours only, closed time does not count');
update public.app_settings set value = '{"enabled": true, "minutes": 15, "working_hours_only": false}'
where key = 'speed_to_lead' and institution_id = '11111111-1111-4111-8111-111111111111';
select private.speed_to_lead_tick();
select is(pg_temp.n('speed_to_lead'), 1, 'with the switch off, the owner hears after 15 minutes as before');

-- Scoring
set local role authenticated;
select pg_temp.as_user('a');
select is((public.score_settings() -> 'config' ->> 'base')::int, 30, 'the screen gets the points with defaults filled in');
select throws_ok($$select public.score_preview('{"base": 200}')$$, '22023', null, 'points out of range are refused');
select is((public.score_preview('{"enabled": true, "base": 80, "rules": {}}') ->> 'likely')::int, 2,
    'the preview counts both open leads as likely with a start of 80');
select is((public.score_preview('{"enabled": false}') ->> 'off')::boolean, true, 'the preview says when the score is off');
reset role;
select set_config('request.jwt.claims', '', true);

-- Days without contact: the leads' stage has a 2-day limit and they are 5 days old.
insert into public.app_settings (institution_id, key, value)
select '11111111-1111-4111-8111-111111111111', 'no_contact', jsonb_build_object('enabled', true, 'stages', jsonb_build_object(s.key, 2))
from public.leads l join public.pipeline_stages s on s.id = l.stage_id where l.id = (select id from k where name = 'l1');
update public.app_settings set value = jsonb_build_object('working_days', '[1, 2, 3, 4, 5, 6, 7]'::jsonb, 'opens',
    to_char(now() at time zone 'Asia/Dhaka', 'HH24') || ':00', 'closes', '23:59')
where key = 'office_calendar' and institution_id = '11111111-1111-4111-8111-111111111111';
delete from public.holidays where institution_id = '11111111-1111-4111-8111-111111111111';
select pg_temp.age(now() - interval '5 days');
set local role authenticated;
select pg_temp.as_user('a');
select is((select sum(value::int)::int from jsonb_each_text(public.no_contact_counts())), 2, 'the screen counts the leads past the limit');
reset role;
select set_config('request.jwt.claims', '', true);
select private.no_contact_tick();
select private.no_contact_tick();
select is(pg_temp.n('no_contact'), 1, 'the owner hears once when the office opens');
select is((select jsonb_array_length(data -> 'lead_ids') from public.notifications where kind = 'no_contact'), 2,
    'the notice lists both leads');
set local session_replication_role = replica;
update public.leads set next_follow_up_at = now() + interval '1 day' where id = (select id from k where name = 'l1');
set local session_replication_role = origin;
set local role authenticated;
select pg_temp.as_user('a');
select is((select sum(value::int)::int from jsonb_each_text(public.no_contact_counts())), 1, 'a lead with a next call ahead is not counted');
reset role;

select * from finish();
rollback;
