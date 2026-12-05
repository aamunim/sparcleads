-- Referral links and the public refer / apply pages (§6.3, 6-B).
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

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
insert into public.courses (id, institution_id, name, is_active) values
    ('c1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'B.Ed', true),
    ('c1000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'M.Ed', true),
    ('c1000000-0000-4000-8000-000000000003', '11111111-1111-4111-8111-111111111111', 'Old', false);
set local role authenticated;

select pg_temp.as_user('a');
insert into k values ('r1', public.referrer_save(null, '{"name": "Rahim Uddin", "phone": "01300000101", "course_id": "c1000000-0000-4000-8000-000000000001", "session": "2018-19"}'));
insert into k values ('r2', public.referrer_save(null, '{"name": "Karim", "phone": "01300000102", "course_name_old": "BA"}'));

select is(public.referral_link_make(pg_temp.s('r1'), '{}') ->> 'main', 'true', 'All courses with the name shown is the main link');
create temp table c (name text primary key, code text);
grant all on c to authenticated, anon;
insert into c values ('one', public.referral_link_make(pg_temp.s('r1'), '{"courses": ["c1000000-0000-4000-8000-000000000002"]}') ->> 'code');
select ok((select code from c where name = 'one') ~ '^[A-Z2-9]{4}-[A-Z2-9]{4}$', 'An extra link has an XXXX-XXXX code');
select is(public.referral_link_make(pg_temp.s('r1'), '{"courses": ["c1000000-0000-4000-8000-000000000002"]}') ->> 'code',
    (select code from c where name = 'one'), 'The same choice returns the same link');
select throws_ok($$ select public.referral_link_make(pg_temp.s('r1'), '{"courses": ["c1000000-0000-4000-8000-000000000003"]}') $$,
    '22023', 'Choose open courses.', 'Closed courses cannot be on a link');
insert into c values ('hidden', public.referral_link_make(pg_temp.s('r1'), '{"hide_name": true}') ->> 'code');

select pg_temp.as_user('d');
select throws_ok($$ select public.referral_links_of(pg_temp.s('r1')) $$, '42501', null, 'A counsellor cannot see links');

-- the public page (anon)
reset role;
set local role anon;
select is((public.public_form_info('test-one', 'public_refer', (select code from c where name = 'one')) -> 'inviter' ->> 'name'),
    'Rahim Uddin', 'The refer page shows who invited');
select is(jsonb_array_length(public.public_form_info('test-one', 'public_refer', (select code from c where name = 'one')) -> 'courses'), 1,
    '... and only the link''s courses');
select is(public.public_form_info('test-one', 'public_refer', (select lower(code) from c where name = 'hidden')) -> 'inviter' -> 'name',
    null, 'A hidden-name link shows no name (codes are not case sensitive)');
select is(jsonb_array_length(public.public_form_info('test-one', 'public_apply') -> 'courses'), 2, 'The apply page offers every open course');
select is(public.public_form_info('test-one', 'public_refer', 'NOPE-NOPE') ->> 'open', 'false', 'A wrong code closes the refer page');
select public.public_refer_open('test-one', (select code from c where name = 'one'));
select public.public_refer_open('test-one', (select code from c where name = 'one'));
reset role;
select is((select opens from public.referral_link_opens where code = (select code from c where name = 'one')), 2, 'Opens are counted per link');

-- accepted entries become inbox referrals
insert into public.public_form_entries (id, institution_id, form_key, fields, phone_norm, score, reasons, status) values
    ('e0000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'public_refer',
     jsonb_build_object('name', 'Friend One', 'phone', '01300000301', 'ref', (select code from c where name = 'one'),
         'call_time', 'সন্ধ্যা', 'education', 'HSC'), '01300000301', 0, '{}', 'accepted'),
    ('e0000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'public_refer',
     jsonb_build_object('name', 'Friend Again', 'phone', '01300000301', 'ref', (select code from c where name = 'one')),
     '01300000301', 0, '{}', 'accepted'),
    ('e0000000-0000-4000-8000-000000000003', '11111111-1111-4111-8111-111111111111', 'public_apply',
     jsonb_build_object('name', 'Walk In', 'phone', '01300000302', 'course_id', 'c1000000-0000-4000-8000-000000000001'),
     '01300000302', 0, '{}', 'accepted');
select is(private.form_entry_accepted('e0000000-0000-4000-8000-000000000001'), null, 'A referral entry makes no lead');
select private.form_entry_accepted('e0000000-0000-4000-8000-000000000002');
select is((select concat_ws('|', count(*), min(channel), min(course_id::text), min(note)) from public.referrals where phone = '01300000301'),
    E'1|referrer_link|c1000000-0000-4000-8000-000000000002|Call time: সন্ধ্যা\nEducation: HSC',
    'It waits once in the inbox, with the link''s only course and the call time');
select isnt(private.form_entry_accepted('e0000000-0000-4000-8000-000000000003'), null, 'A plain apply entry still makes a lead');

-- a merge moves the links
set local role authenticated;
select pg_temp.as_user('a');
select public.referrer_merge(pg_temp.s('r2'), pg_temp.s('r1'));
select is((select count(*)::int from jsonb_array_elements(public.referral_links_of(pg_temp.s('r2')) -> 'links')), 4,
    'After a merge the kept referrer has its main link and the moved links');
reset role;
select is(private.referral_link_resolve('11111111-1111-4111-8111-111111111111',
    (select ref_code from public.referrers where id = pg_temp.s('r1'))) ->> 'referrer_id', pg_temp.s('r2')::text,
    'The merged referrer''s main link still works, for the kept referrer');

select * from finish();
rollback;
