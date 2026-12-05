-- Referrers, the referral inbox and rewards (§6.1–6.2, 6-A).
begin;
create extension if not exists pgtap with schema extensions;
select plan(21);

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
set local role authenticated;



reset role;
insert into public.courses (id, institution_id, name) values
    ('c1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'B.Ed');
insert into public.institutions (id, slug, name, status) values ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
set local role authenticated;

select pg_temp.as_user('a');
select is(public.referrals_access(), '{"view": true, "manage": true, "rewards": true}'::jsonb, 'The owner sees, manages and pays rewards');

select pg_temp.as_user('d');
select throws_ok($$ select public.referrers_list('{}') $$, '42501', null, 'A counsellor has no access to Referrals');

select pg_temp.as_user('b');
select throws_ok($$ select public.referrer_save(null, '{"name": "X", "course_name_old": "BA"}') $$, '42501', null,
    'A Team Leader sees referrers but cannot add them');

select pg_temp.as_user('a');
insert into k values ('r1', public.referrer_save(null, '{"name": "Rahim Uddin", "phone": "01300000101", "course_name_old": "B.Ed (2019)"}'));
select throws_ok($$ select public.referrer_save(null, '{"name": "Other", "phone": "01300000101", "course_id": "c1000000-0000-4000-8000-000000000001"}') $$,
    '23505', 'Rahim Uddin already has this number.', 'The same phone cannot be saved twice in one institution');
reset role;
insert into public.referrers (institution_id, name, phone, course_name_old) values
    ('22222222-2222-4222-8222-222222222222', 'Elsewhere', '01300000101', 'BA');
select is((select count(*)::int from public.referrers where phone = '01300000101'), 2, '... but can be in another institution');
set local role authenticated;
select pg_temp.as_user('a');

-- staff add two referrals; one number is already a lead
select public.create_lead('{"name": "Old Lead", "phone": "01300000202"}', array['c1000000-0000-4000-8000-000000000001'::uuid]);
insert into k values ('x1', (public.referral_add(pg_temp.s('r1'), '{"name": "Nila", "phone": "01300000201"}') ->> 'id')::uuid);
select is(public.referral_add(pg_temp.s('r1'), '{"name": "Old", "phone": "01300000202"}') -> 'lead' ->> 'name', 'Old Lead',
    'Adding a number that is already a lead says so');
insert into k values ('x2', (select id from public.referrals where phone = '01300000202'));
select throws_ok($$ select public.referral_add(pg_temp.s('r1'), '{"name": "Nila again", "phone": "01300000201"}') $$, '23505',
    'This number is already waiting in the referral inbox.', 'A number waits in the inbox only once');
select is((public.referral_inbox('new') ->> 'new')::int, 2, 'Both wait in the inbox');

insert into k values ('l1', public.referral_import(pg_temp.s('x1'), array['c1000000-0000-4000-8000-000000000001'::uuid]));
select is((select (l.referred_by_referrer_id, s.key)::text from public.leads l join public.lead_sources s on s.id = l.source_id
           where l.id = pg_temp.s('l1')), (pg_temp.s('r1'), 'referral')::text, 'Import makes a lead with source Referral and the referrer');
select throws_ok($$ select public.referral_import(pg_temp.s('x2'), array['c1000000-0000-4000-8000-000000000001'::uuid]) $$, '23505', null,
    'A number that is already a lead is not imported twice');
select is(public.referral_credit(pg_temp.s('x2')) ->> 'ok', 'true', '... it gets credit instead');

-- rewards: 500 a confirmed admission, a 1000 bonus at 2
-- no confirmation steps: admitted is confirmed
select public.set_setting('workflow', '{"enabled": false}', 0);
select public.set_setting('referrals', '{"rewards_on": true, "amount": 500, "by_course": {}, "tiers": [{"at": 2, "amount": 1000}]}', 0);
reset role;
select set_config('app.lead_system_write', 'on', true);
update public.leads set admitted_at = now(), admitted_course_id = 'c1000000-0000-4000-8000-000000000001'
where referred_by_referrer_id = (select id from k where name = 'r1');
select set_config('app.lead_system_write', 'off', true);
select is((select array_agg(kind || ':' || amount || ':' || status order by kind, amount) from public.referral_rewards
           where referrer_id = (select id from k where name = 'r1')),
    array['admission:500:due', 'admission:500:due', 'bonus:1000:due'], 'Two confirmed admissions earn two rewards and the bonus once');
set local role authenticated;

select pg_temp.as_user('b');
select is((select count(*)::int from public.referral_rewards), 0, 'Without the rewards right nobody sees reward amounts');

select pg_temp.as_user('a');
select public.referral_reward_set((select id from public.referral_rewards where lead_id = pg_temp.s('l1')), 'paid', 'bkash');
reset role;
select set_config('app.lead_system_write', 'on', true);
update public.leads set admitted_at = null where referred_by_referrer_id = (select id from k where name = 'r1');
select set_config('app.lead_system_write', 'off', true);
select is((select array_agg(kind || ':' || status || ':' || coalesce(flagged, '-') order by kind, status) from public.referral_rewards
           where referrer_id = (select id from k where name = 'r1')),
    array['admission:cancelled:-', 'admission:paid:admission_cancelled', 'bonus:cancelled:-'],
    'Cancelled admissions cancel due rewards and the bonus; a paid one is flagged');
set local role authenticated;

select pg_temp.as_user('a');
insert into k values ('x3', (public.referral_add(pg_temp.s('r1'), '{"name": "Rina", "phone": "01300000203"}') ->> 'id')::uuid);
select public.referral_reject(pg_temp.s('x3'), 'Wrong number');
select public.referral_reject(pg_temp.s('x3'), null, true);
select is((select status from public.referrals where id = pg_temp.s('x3')), 'new', 'A reject can be undone right away');

select is(public.referrers_top() -> 0 ->> 'name', 'Rahim Uddin', 'Top referrers lists who referred');

select is((public.referrers_list('{"chip": "referred", "sort": "admitted"}') -> 'rows' -> 0 ->> 'leads')::int, 2,
    'The list counts the leads a referrer brought');
select is(jsonb_array_length(public.referrer_get(pg_temp.s('r1')) -> 'rewards'), 3, 'The page shows rewards to the owner');
select alike(public.referrer_thanks(pg_temp.s('r1'), pg_temp.s('l1')) ->> 'message', '%Rahim%Nila%B.Ed%',
    'The thanks message is filled in');
select is(public.referrers_import('[{"name": "Karim", "phone": "01300000301", "whatsapp": "01300000302"},
    {"name": "", "phone": "01300000303"}, {"name": "Rahim again", "phone": "01300000101"}]',
    'c1000000-0000-4000-8000-000000000001') - 'errors',
    '{"added": 1, "updated": 0, "there": 1, "failed": 1}'::jsonb, 'Import adds new rows, skips known numbers and reports bad rows');
insert into k values ('r2', public.referrer_save(null, '{"name": "Karim WA", "phone": "01300000302", "course_name_old": "BA"}'));
select public.referrer_merge((select id from public.referrers where phone = '01300000301'), pg_temp.s('r2'));
select is((select deleted_at is not null from public.referrers where id = pg_temp.s('r2')), true, 'Merging removes the second one');

select * from finish();
rollback;
