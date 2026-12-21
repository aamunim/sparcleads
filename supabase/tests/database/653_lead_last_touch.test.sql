-- The last call or note on the lead card, and the newest few for the peek sheet (D277).
begin;
create extension if not exists pgtap with schema extensions;
select plan(7);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bina@test.invalid');
insert into public.profiles (id, full_name) values
    ('a0000000-0000-4000-8000-00000000000a', 'Asha'), ('b0000000-0000-4000-8000-00000000000b', 'Bina')
    on conflict (id) do update set full_name = excluded.full_name;
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('22222222-2222-4222-8222-222222222222', 'b0000000-0000-4000-8000-00000000000b', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '22222222-2222-4222-8222-222222222222');

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(n text) returns uuid language sql as $$ select id from k where name = n $$;
grant execute on function pg_temp.s(text) to authenticated;
create function pg_temp.lr(n text) returns jsonb language sql as $$
    select r from jsonb_array_elements(public.leads_list('{"closed": "all"}') -> 'rows') r where (r ->> 'id')::uuid = pg_temp.s(n) $$;
grant execute on function pg_temp.lr(text) to authenticated;

select set_config('request.jwt.claims', '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
insert into k values ('l1', public.create_lead('{"name": "Ayaan", "phone": "01300000081"}', '{}'));
insert into k values ('l2', public.create_lead('{"name": "Borna", "phone": "01300000082"}', '{}'));

-- 1. nothing yet
select is(pg_temp.lr('l1') -> 'last_touch', 'null'::jsonb, 'no call or note: no last touch');

-- 2. a call with its note (written an hour back; call history cannot be edited afterwards)
reset role;
select set_config('request.jwt.claims', '', true);
insert into public.call_logs (id, institution_id, lead_id, user_id, called_at, outcome, direction, source, channel, notes, duration_sec)
values ('ca000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', pg_temp.s('l1'),
        'a0000000-0000-4000-8000-00000000000a', now() - interval '1 hour', 'connected', 'outgoing', 'app', 'phone', 'Wants hostel', 95);
select set_config('request.jwt.claims', '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
select is((select jsonb_build_array(r ->> 'kind', r ->> 'outcome', r ->> 'text', (r ->> 'duration_sec')::int, r ->> 'by')
    from (select pg_temp.lr('l1') -> 'last_touch' as r) x),
    '["call", "connected", "Wants hostel", 95, "Asha"]'::jsonb, 'the call, its note, length and who');

-- 3. a later note wins
select public.add_lead_note(array[pg_temp.s('l1')], 'Father will visit on Sunday');
select is((select jsonb_build_array(r ->> 'kind', r ->> 'text') from (select pg_temp.lr('l1') -> 'last_touch' as r) x),
    '["note", "Father will visit on Sunday"]'::jsonb, 'the newer note is the last touch');

-- 4. the other lead is untouched
select is(pg_temp.lr('l2') -> 'last_touch', 'null'::jsonb, 'other leads stay empty');

-- 5–6. the peek list: newest first, and its limit
select is((select jsonb_agg(t ->> 'kind') from jsonb_array_elements(public.lead_touches(pg_temp.s('l1'))) t),
    '["note", "call"]'::jsonb, 'newest first, calls and notes together');
select is(jsonb_array_length(public.lead_touches(pg_temp.s('l1'), 1)), 1, 'the limit is kept');

-- 7. another institution sees nothing
select set_config('request.jwt.claims', '{"sub": "b0000000-0000-4000-8000-00000000000b", "session_id": "5e550000-0000-4000-8000-00000000000b", "role": "authenticated", "aal": "aal1"}', true);
select is(public.lead_touches(pg_temp.s('l1')), '[]'::jsonb, 'another institution sees no calls or notes');

select * from finish();
rollback;
