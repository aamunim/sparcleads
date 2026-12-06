-- Four-eyes delete, break-glass and the nightly platform stats (§8.4.2, §8.4.5, §8.4.10, 8-K).
begin;
create extension if not exists pgtap with schema extensions;
select plan(21);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('e0000000-0000-4000-8000-00000000000e', 'second@test.invalid'),
    ('f0000000-0000-4000-8000-00000000000f', 'platform@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'billing@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('22222222-2222-4222-8222-222222222222', 'a0000000-0000-4000-8000-00000000000a', 'owner');
insert into public.platform_admins (user_id, role, full_name) values
    ('f0000000-0000-4000-8000-00000000000f', 'owner', 'First'),
    ('e0000000-0000-4000-8000-00000000000e', 'owner', 'Second'),
    ('b0000000-0000-4000-8000-00000000000b', 'billing', 'Billing');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'role', 'authenticated', 'aal', 'aal2')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table t (name text primary key, v jsonb);
grant all on t to authenticated;

-- four-eyes delete
set local role authenticated;
select pg_temp.as_user('b');
select throws_ok($$select public.platform_delete_request('11111111-1111-4111-8111-111111111111', 'Test One', 'Customer asked in writing')$$,
    '42501', null, 'Billing staff can''t delete');
select pg_temp.as_user('f');
select throws_ok($$select public.platform_delete_request('11111111-1111-4111-8111-111111111111', 'Test 1', 'Customer asked in writing')$$,
    '22023', null, 'The name must be typed exactly');
insert into t values ('r1', public.platform_delete_request('11111111-1111-4111-8111-111111111111', 'Test One', 'Customer asked in writing'));
select is((select v ->> 'state' from t where name = 'r1'), 'pending', 'A request waits for a second admin');
select throws_ok($$select public.platform_delete_request('11111111-1111-4111-8111-111111111111', 'Test One', 'Customer asked again')$$,
    '23505', null, 'One waiting request per institution');
select throws_ok(format('select public.platform_delete_decide(%L, true)', (select v ->> 'id' from t where name = 'r1')),
    '42501', 'Another platform admin has to approve this.', 'The asker can''t approve');
select pg_temp.as_user('e');
insert into t values ('d1', public.platform_delete_decide((select (v ->> 'id')::uuid from t where name = 'r1'), true, 'Checked the letter'));
select is((select v ->> 'state' from t where name = 'd1'), 'done', 'A second admin approves');
select ok((select v ->> 'certificate_id' from t where name = 'd1') is not null, 'with a deletion certificate');
reset role;
select is((select status from public.institutions where slug = 'test-one'), 'deleted', 'and the institution is deleted');
select ok(exists (select 1 from public.platform_audit where action = 'institution.delete_approved'), 'Approval is audited');
set local role authenticated;
select pg_temp.as_user('f');
insert into t values ('r2', public.platform_delete_request('22222222-2222-4222-8222-222222222222', 'Test Two', 'Duplicate sign-up by mistake'));
select pg_temp.as_user('e');
select is(public.platform_delete_decide((select (v ->> 'id')::uuid from t where name = 'r2'), false, 'Not sure yet') ->> 'state', 'rejected',
    'or rejects it');
select pg_temp.as_user('f');
insert into t values ('r3', public.platform_delete_request('22222222-2222-4222-8222-222222222222', 'Test Two', 'Duplicate sign-up by mistake'));
reset role;
update public.platform_delete_requests set expires_at = now() - interval '1 minute' where id = (select (v ->> 'id')::uuid from t where name = 'r3');
set local role authenticated;
select pg_temp.as_user('e');
select throws_ok(format('select public.platform_delete_decide(%L, true)', (select v ->> 'id' from t where name = 'r3')),
    '22023', null, 'A request expires after 48 hours');

-- break-glass
select throws_ok($$select public.platform_break_glass('22222222-2222-4222-8222-222222222222', 'view', 'Data looks broken for owner')$$,
    '42501', 'Break-glass is turned off.', 'Break-glass is off by default');
select pg_temp.as_user('b');
select throws_ok($$select public.platform_break_glass_set(true, 'incident 42')$$, '42501', null, 'Only a Platform owner turns it on');
select pg_temp.as_user('f');
select lives_ok($$select public.platform_break_glass_set(true, 'incident 42')$$, 'A Platform owner turns it on');
select ok(public.platform_break_glass_status() @> '{"enabled": true, "can_use": true}', 'and it shows as on');
insert into t values ('g', to_jsonb(public.platform_break_glass('22222222-2222-4222-8222-222222222222', 'view', 'Data looks broken for owner')));
reset role;
select is((select status || ':' || break_glass || ':' || (ends_at <= now() + interval '1 hour') from public.support_grants
           where id = (select (v #>> '{}')::uuid from t where name = 'g')), 'allowed:true:true', 'It opens one hour at once');
select ok(exists (select 1 from public.notifications where institution_id = '22222222-2222-4222-8222-222222222222' and kind = 'support_access'),
    'the owner is told');
select ok(exists (select 1 from public.audit_log where institution_id = '22222222-2222-4222-8222-222222222222' and action = 'support.break_glass'),
    'and the institution''s audit log shows it');

-- stats
insert into public.invoices (id, institution_id, number, total, status, paid_at)
values ('99999999-9999-4999-8999-999999999999', '22222222-2222-4222-8222-222222222222', 'INV-TEST-1', 500, 'paid', now() - interval '1 day');
insert into public.billing_payments (institution_id, invoice_id, method, amount, status, settled_at)
values ('22222222-2222-4222-8222-222222222222', '99999999-9999-4999-8999-999999999999', 'manual', 500, 'succeeded',
        ((now() at time zone 'Asia/Dhaka')::date - 1)::timestamp at time zone 'Asia/Dhaka' + interval '10 hours');
select is(private.platform_stats_tick(), 7, 'The first run fills the last 7 days');
select is(private.platform_stats_tick(), 1, 'later runs redo yesterday only');
select is((select collected from public.platform_daily_stats where day = (now() at time zone 'Asia/Dhaka')::date - 1), 500::numeric,
    'Money received is counted on its Dhaka day');

select * from finish();
rollback;
