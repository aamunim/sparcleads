-- One action on many leads is one line of the change log (D356): the count, its leads, paging, and what stays apart.
begin;
create extension if not exists pgtap with schema extensions;
select plan(12);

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

create function pg_temp.feed(p_kinds text[] default null, p_q text default null) returns jsonb language sql as $$
    select public.activity_groups(pg_temp.today(), pg_temp.today(), null, p_kinds, p_q) $$;
insert into k values ('l3', public.create_lead('{"name": "Salma", "phone": "01711000003"}'));

select pg_temp.as_user('c');
select throws_ok($$select pg_temp.feed()$$, '42501', null, 'counsellors are refused');

select pg_temp.as_user('a');
select is((select array_agg((x ->> 'n')::int order by (x ->> 'n')::int) from jsonb_array_elements(pg_temp.feed()) x), array[1, 2],
    'the lead of one person and the two of another: two lines');
select public.bulk_set_rating(array[pg_temp.s('l1'), pg_temp.s('l2'), pg_temp.s('l3')], 'hot');
select is(jsonb_array_length(pg_temp.feed(array['rating'])), 1, 'one line for a rating set on three leads');
select is(pg_temp.feed(array['rating']) -> 0 ->> 'n', '3', 'which says three');
select is((select array_agg(x ->> 'name') from jsonb_array_elements(pg_temp.feed(array['rating']) -> 0 -> 'leads') x),
    array['Karim', 'Rahim', 'Salma'], 'and names them');
select is(pg_temp.feed(array['rating'], 'karim') -> 0 ->> 'n', '1', 'a search counts only what it found');
select is(pg_temp.feed(array['rating'], 'karim') -> 0 ->> 'lead', 'Karim', 'one lead keeps its name on the line');
select is(jsonb_array_length(public.activity_groups(pg_temp.today(), pg_temp.today(), null, null, null,
    (pg_temp.feed() -> 0 ->> 'at')::timestamptz, (pg_temp.feed() -> 0 ->> 'id')::bigint)), jsonb_array_length(pg_temp.feed()) - 1,
    'the next page starts after the whole group');
select public.delete_leads(array[pg_temp.s('l1'), pg_temp.s('l2')]);
select is((select x ->> 'n' from jsonb_array_elements(pg_temp.feed()) x where x ->> 'action' = 'deleted'), '2', 'two deleted leads are one line');
reset role;
insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
select '11111111-1111-4111-8111-111111111111', pg_temp.s(x), 'a0000000-0000-4000-8000-00000000000a', 'note_deleted', '{}'
from unnest(array['l2', 'l3']) x;
set local role authenticated;
select is(jsonb_array_length(pg_temp.feed(array['removed_entry'])), 2, 'deleted notes stay apart');
select is(pg_temp.feed(array['removed_entry']) -> 1 ->> 'can_restore', 'true', 'because each can come back');
select is(jsonb_array_length(public.activity_feed(pg_temp.today(), pg_temp.today(), null, array['rating'])), 3, 'older apps still get a line for each lead');

select * from finish();
rollback;
