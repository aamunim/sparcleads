-- Whose credit runs out, whose webhooks gave up and whose SMS failed, on the console's dashboard (D329).
begin;
create extension if not exists pgtap with schema extensions;
select plan(10);
insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('f0000000-0000-4000-8000-00000000000f', 'platform@test.invalid');
insert into public.platform_admins (user_id, role) values ('f0000000-0000-4000-8000-00000000000f', 'owner');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active'),
    ('33333333-3333-4333-8333-333333333333', 'test-three', 'Test Three', 'suspended');
-- the platform offers SMS; One and Three use it, Two has a company of its own
update private.platform_service set sms = coalesce(sms, '{}') || '{"on": true, "send_url": "https://sms.example.org/?to={number}&text={message}", "sender_id": "SPARC"}', sms_key = 'k';
select ok(private.platform_sms_offered(), 'The platform offers SMS');
insert into public.sms_providers (institution_id, name, send_url, is_active, is_platform) values
    ('11111111-1111-4111-8111-111111111111', 'Platform', 'https://platform.invalid/', true, true),
    ('33333333-3333-4333-8333-333333333333', 'Platform', 'https://platform.invalid/', true, true);
insert into public.credit_wallets (institution_id, kind, balance, reference) values
    ('11111111-1111-4111-8111-111111111111', 'sms', 500, 1000),
    ('22222222-2222-4222-8222-222222222222', 'sms', 0, 1000),
    ('33333333-3333-4333-8333-333333333333', 'sms', 0, 1000)
on conflict (institution_id, kind) do update set balance = excluded.balance, reference = excluded.reference;

create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'role', 'authenticated', 'aal', 'aal2')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create function pg_temp.health(p_key text) returns jsonb language sql as $$ select public.platform_dashboard(30) -> 'health' -> p_key $$;
grant execute on function pg_temp.health(text) to authenticated;

select pg_temp.as_user('f');
set local role authenticated;
select is(pg_temp.health('credits_low'), '[]'::jsonb, 'Half full is not low; an own SMS company and a suspended institution do not count');
reset role;
update public.credit_wallets set balance = 200 where institution_id = '11111111-1111-4111-8111-111111111111' and kind = 'sms';
select is((select count(*)::int from private.credits_low()), 0, 'Exactly 20% is not yet low');
update public.credit_wallets set balance = 199 where institution_id = '11111111-1111-4111-8111-111111111111' and kind = 'sms';
set local role authenticated;
select is(pg_temp.health('credits_low'),
    '[{"id": "11111111-1111-4111-8111-111111111111", "kind": "sms", "left": 199, "name": "Test One"}]'::jsonb, 'Under 20% is low');
reset role;
delete from public.credit_wallets where institution_id = '11111111-1111-4111-8111-111111111111' and kind = 'sms';
select is((select balance from private.credits_low()), 0, 'Never had credit: nothing left');
update public.institutions set is_practice = true where id = '11111111-1111-4111-8111-111111111111';
select is((select count(*)::int from private.credits_low()), 0, 'A practice institution does not count');

-- webhooks and SMS, by institution
insert into public.webhooks (id, institution_id, name, url, events) values
    ('77777777-0000-4000-8000-000000000001', '22222222-2222-4222-8222-222222222222', 'CRM', 'https://hook.example.org/x', '{lead.created}');
insert into public.webhook_deliveries (institution_id, webhook_id, event, payload, status, done_at) values
    ('22222222-2222-4222-8222-222222222222', '77777777-0000-4000-8000-000000000001', 'lead.created', '{}', 'dead', now()),
    ('22222222-2222-4222-8222-222222222222', '77777777-0000-4000-8000-000000000001', 'lead.created', '{}', 'dead', now() - interval '2 days');
insert into public.contact_points (id, institution_id, kind, value_hash) values
    ('88888888-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'phone', 'h1'),
    ('88888888-0000-4000-8000-000000000002', '22222222-2222-4222-8222-222222222222', 'phone', 'h2');
insert into public.message_ledger (institution_id, contact_point_id, channel, class, source, status, send_at) values
    ('11111111-1111-4111-8111-111111111111', '88888888-0000-4000-8000-000000000001', 'sms', 'transactional', 'system', 'failed', now()),
    ('22222222-2222-4222-8222-222222222222', '88888888-0000-4000-8000-000000000002', 'sms', 'transactional', 'system', 'failed', now()),
    ('22222222-2222-4222-8222-222222222222', '88888888-0000-4000-8000-000000000002', 'sms', 'transactional', 'system', 'failed', now()),
    ('22222222-2222-4222-8222-222222222222', '88888888-0000-4000-8000-000000000002', 'sms', 'transactional', 'system', 'sent', now());
set local role authenticated;
select is(pg_temp.health('dead_webhooks_of'), '[{"n": 1, "id": "22222222-2222-4222-8222-222222222222", "name": "Test Two"}]'::jsonb,
    'Webhooks of the last 24 hours, by institution');
select is(pg_temp.health('sms_failed_of') -> 0, '{"n": 2, "id": "22222222-2222-4222-8222-222222222222", "name": "Test Two"}'::jsonb,
    'Failed SMS: the most first');
select is(jsonb_array_length(pg_temp.health('sms_failed_of')), 2, 'Both institutions are named');
select throws_ok($$select private.credits_low()$$, '42501', null, 'The list itself is not for the browser');
select * from finish();
rollback;
