-- Institution lifecycle, closing and export (spec §1.27).
begin;
create extension if not exists pgtap with schema extensions;
select plan(21);

insert into auth.users (id, email) values
    ('0a000000-0000-4000-8000-00000000000b', 'omar@test.invalid'),
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status, trial_ends_at) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'trial', now() - interval '1 hour'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active', null);
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', '0a000000-0000-4000-8000-00000000000b', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('22222222-2222-4222-8222-222222222222', '0a000000-0000-4000-8000-00000000000b', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000b', '0a000000-0000-4000-8000-00000000000b', '22222222-2222-4222-8222-222222222222'),
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');

-- The hourly lifecycle
select is(private.subscription_lifecycle(), 1, 'an ended trial moves');
select is((select status from public.institutions where slug = 'test-one'), 'grace', 'to grace');
select ok(exists (select 1 from public.notifications where kind = 'billing'), 'and the Owner is told');
select is(private.subscription_lifecycle(), 0, 'an idle run changes nothing');
update public.institutions set status_changed_at = now() - interval '8 days' where slug = 'test-one';
select is(private.subscription_lifecycle(), 1, 'trial grace (7 days) ends');
select is((select status from public.institutions where slug = 'test-one'), 'read_only', 'then the institution is read-only');
select ok(exists (select 1 from public.audit_log where action = 'institution.status_changed'), 'each change is audited');

-- Read-only: Asha (Admin) can read, not write
select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
select ok(public.is_active_member() and not public.can_write(), 'read-only members can read but not write');
select throws_ok($$select public.request_closing('Test One')$$, '42501', null, 'only the account owner can close');

-- Omar, account owner of Two, closes it
reset role;
update public.institutions set account_owner_id = '0a000000-0000-4000-8000-00000000000b';
select set_config('request.jwt.claims',
    '{"sub": "0a000000-0000-4000-8000-00000000000b", "session_id": "5e550000-0000-4000-8000-00000000000b", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
select throws_ok($$select public.request_closing('Test Two')$$, '42501', null, 'closing needs two-step sign-in');
select set_config('request.jwt.claims',
    '{"sub": "0a000000-0000-4000-8000-00000000000b", "session_id": "5e550000-0000-4000-8000-00000000000b", "role": "authenticated", "aal": "aal2"}', true);
select throws_ok($$select public.request_closing('Wrong name')$$, '22023', null, 'the name must be typed exactly');
select lives_ok($$select public.request_closing(' test two ', true)$$, 'closing is requested');
select is((select status from public.institutions where slug = 'test-two'), 'closing', 'status closing');
select lives_ok($$select public.cancel_closing()$$, 'and can be cancelled');
select is((select status from public.institutions where slug = 'test-two'), 'active', 'back to active');

-- Export
select ok(public.export_start('{}', 'csv') is not null, 'the account owner starts an export');
select throws_ok($$select public.export_start('{}', 'csv')$$, '55000', null, 'one export at a time');
reset role;
set local role service_role;
select ok('memberships' = any (public.export_tables()) and not ('session_context' = any (public.export_tables())),
    'the worker exports tenant tables, never session context');
select ok((public.export_claim()) ->> 'id' is not null, 'the worker claims the job');
select is(jsonb_array_length(public.export_page((select id from public.export_jobs limit 1), 'memberships')), 1,
    'a page holds only that institution''s rows');

-- Deleting an institution leaves no tenant rows and a certificate
reset role;
select private.tenant_delete('11111111-1111-4111-8111-111111111111', null);
select is((select count(*)::int from public.memberships where institution_id = '11111111-1111-4111-8111-111111111111')
        + (select count(*)::int from public.roles where institution_id = '11111111-1111-4111-8111-111111111111')
        + (select count(*)::int from public.audit_log where institution_id = '11111111-1111-4111-8111-111111111111'), 0,
    'deletion leaves no tenant rows, and a certificate is kept')
    from public.deletion_certificates where deleted_institution_id = '11111111-1111-4111-8111-111111111111';

select * from finish();
rollback;
