-- Credits, leaderboard, levels and badges (§4.5).
begin;
create extension if not exists pgtap with schema extensions;
select plan(15);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bina@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipu@test.invalid');
insert into public.profiles (id, full_name) values
    ('a0000000-0000-4000-8000-00000000000a', 'Asha'), ('b0000000-0000-4000-8000-00000000000b', 'Bina'),
    ('c0000000-0000-4000-8000-00000000000c', 'Kamal'), ('d0000000-0000-4000-8000-00000000000d', 'Dipu')
on conflict (id) do update set full_name = excluded.full_name;
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
-- Bina leads a team of Kamal; Dipu is on no team
insert into public.memberships (institution_id, user_id, role_key, team_lead_id) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner', null),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'team_leader', null),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor', 'b0000000-0000-4000-8000-00000000000b'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor', null);
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', '11111111-1111-4111-8111-111111111111');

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
create function pg_temp.person(p jsonb, u text) returns jsonb language sql as $$
    select e from jsonb_array_elements(p -> 'people') e where e ->> 'user_id' = u $$;
grant execute on function pg_temp.person(jsonb, text) to authenticated;
set local role authenticated;


-- Kamal: 2 calls (one talked 5 min), a lead added; Dipu: one call
select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000097"}', '{}'));
select public.log_call(pg_temp.s('l1'), 'connected', null, 300);
select pg_temp.as_user('d');
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01300000098"}', '{}'));
select public.log_call(pg_temp.s('l2'), 'no_answer', null, 0);

-- Kamal: lead added 5 + call 1 + talked 3 + 5 min = 14; Dipu: lead added 5 + call 1 = 6
select pg_temp.as_user('c');
select is((public.leaderboard(pg_temp.today(), pg_temp.today()) -> 'rows' -> 0 ->> 'name'), 'Kamal', 'Kamal leads');
select is((public.leaderboard(pg_temp.today(), pg_temp.today()) -> 'rows' -> 0 ->> 'total')::int, 14, 'his credits');
select is((public.leaderboard(pg_temp.today(), pg_temp.today()) -> 'me' ->> 'rank')::int, 1, 'his place');
select is((public.credit_breakdown('c0000000-0000-4000-8000-00000000000c', pg_temp.today(), pg_temp.today()) ->> 'total')::int, 14,
    'his own breakdown');
select throws_ok($$select public.credit_breakdown('d0000000-0000-4000-8000-00000000000d', pg_temp.today(), pg_temp.today())$$, '42501',
    'Only the Super Admin sees other people''s breakdown.', 'not someone else''s');
select pg_temp.as_user('d');
select is((public.leaderboard(pg_temp.today(), pg_temp.today()) -> 'me' -> 'ahead' ->> 'by')::int, 8, 'Dipu sees how far ahead #1 is');
select is((public.credit_status() ->> 'rank')::int, 2, 'Home shows Dipu''s place this week');

-- the Super Admin
select pg_temp.as_user('a');
select lives_ok($$select public.credit_adjust('d0000000-0000-4000-8000-00000000000d', 20, 'Helped at the fair')$$, 'give credits');
select is((public.leaderboard(pg_temp.today(), pg_temp.today()) -> 'rows' -> 0 ->> 'name'), 'Dipu', 'given credits count at once');
select ok(public.credit_breakdown('d0000000-0000-4000-8000-00000000000d', pg_temp.today(), pg_temp.today()) -> 'adjustments' -> 0 is not null,
    'the Super Admin sees anyone''s breakdown');
select lives_ok($$select public.leaderboard_hide('d0000000-0000-4000-8000-00000000000d', true)$$, 'leave Dipu out');
select is(jsonb_array_length(public.leaderboard(pg_temp.today(), pg_temp.today()) -> 'left_out'), 1, 'the left-out list');
select pg_temp.as_user('c');
select throws_ok($$select public.credit_adjust('c0000000-0000-4000-8000-00000000000c', 100, 'me')$$, '42501',
    'Only the Super Admin can give or take credits.', 'nobody else gives credits');

-- rules: talked worth 10, and credits switched off
select pg_temp.as_user('a');
select lives_ok($$select public.set_setting('credits', '{"enabled": false}', 0)$$, 'switch credits off');
select is(public.leaderboard(pg_temp.today(), pg_temp.today()) ->> 'enabled', 'false', 'no leaderboard while off');

select * from finish();
rollback;
