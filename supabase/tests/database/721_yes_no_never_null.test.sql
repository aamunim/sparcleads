-- Yes/no answers the app reads as true or false are never null, and a save that comes too late is answered once;
-- two-step sign-in can be reset for a member (D392).
begin;
create extension if not exists pgtap with schema extensions;
select plan(7);

insert into auth.users (id, email) values 
    ('a0000000-0000-4000-8000-00000000000a', 'a@test.invalid'), ('b0000000-0000-4000-8000-00000000000b', 'b@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key, status) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin', 'active'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'counsellor', 'active');
insert into public.leads (id, institution_id, name, phone) values
    ('22222222-2222-4222-8222-222222222222', '11111111-1111-4111-8111-111111111111', 'Lead One', '01300000001');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
update public.institutions set account_owner_id = null where slug = 'test-one';

select is(private.ai_chance_json('22222222-2222-4222-8222-222222222222') -> 'queued', 'false'::jsonb,
    'a lead without an AI chance is not in the queue');

select is((select string_agg(p.oid::regprocedure::text, ', ') from pg_proc p join pg_namespace n on n.oid = p.pronamespace
        where n.nspname in ('public', 'private') and p.prosrc ~ $$'(40001|40P01)'|serialization_failure|deadlock_detected$$), null,
    'no function raises a code that makes the API run the call again and again');

select is((select string_agg(p.oid::regprocedure::text || ' ' || m[1], ', ') from pg_proc p join pg_namespace n on n.oid = p.pronamespace,
        regexp_matches(p.prosrc, $$audit\w*\s*\([^';]*'([^']+)'\s*,$$, 'g') m
        where n.nspname in ('public', 'private') and m[1] !~ '^[a-z_]+\.[a-z_]+$'), null, 'the audit log takes the name of every action');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-4000-8000-00000000000a","role":"authenticated","session_id":"5e550000-0000-4000-8000-00000000000a"}', true);
select is(public.boot_info() #> '{memberships,0,is_account_owner}', 'false'::jsonb,
    'nobody is the account owner of an institution that has none');
select is(public.switch_institution('11111111-1111-4111-8111-111111111111') -> 'is_account_owner', 'false'::jsonb,
    'opening it says so too');

select lives_ok($$select public.reset_member_two_step('b0000000-0000-4000-8000-00000000000b', true)$$, 'an admin resets two-step sign-in of a member');
reset role;
select is((select count(*)::int from public.audit_log where action = 'security.reset_two_step'), 1, 'it is in the log');

select * from finish();
rollback;
