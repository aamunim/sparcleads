-- Console settings, the institutions list, notes and status history, and support unread (§8.4, §8.5.10, 8-G).
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'billing@test.invalid'),
    ('e0000000-0000-4000-8000-00000000000e', 'engineer@test.invalid'),
    ('f0000000-0000-4000-8000-00000000000f', 'platform@test.invalid');
insert into public.institutions (id, slug, name, status, trial_ends_at, phone) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'trial', now() + interval '3 days', '01300000601'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Second College', 'active', null, null);
update public.institutions set account_owner_id = 'a0000000-0000-4000-8000-00000000000a' where id = '11111111-1111-4111-8111-111111111111';
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner');
insert into public.platform_admins (user_id, role) values
    ('f0000000-0000-4000-8000-00000000000f', 'owner'),
    ('b0000000-0000-4000-8000-00000000000b', 'billing'),
    ('e0000000-0000-4000-8000-00000000000e', 'engineer');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'role', 'authenticated', 'aal', 'aal2')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;

set local role authenticated;
select pg_temp.as_user('a');
select throws_ok($$select public.platform_settings()$$, '42501', null, 'Not for institution users');
select throws_ok($$select public.platform_institutions_list()$$, '42501', null, 'nor the list');
select is(public.platform_support_unread(), 0, 'Unread is 0 for non-staff');

-- settings
select pg_temp.as_user('b');
select ok((public.platform_settings() ->> 'can_billing')::boolean and not (public.platform_settings() ->> 'can_app')::boolean,
    'Billing staff may change billing settings only');
select is(public.platform_settings_save('{"billing": {"vat_pct": 15, "seller": {"name": " Platform Ltd "}, "bank": "Bank A",
    "gateways": ["bkash", "paypal"]}, "trial_days": 21, "proration": "none"}', 'Launch prices'), 3, 'Three settings saved');
select is(public.platform_settings() #> '{values,billing}',
    '{"vat_pct": 15, "seller": {"name": "Platform Ltd"}, "bank": "Bank A", "gateways": ["bkash"]}'::jsonb, 'Cleaned: trimmed, unknown gateways dropped');
select is(public.platform_settings_save('{"trial_days": 21}', 'Again'), 0, 'An unchanged value is not saved again');
select throws_ok($$select public.platform_settings_save('{"min_supported_version_code": 5}', 'Force update')$$, '42501', null,
    'App settings need platform.flags');
select throws_ok($$select public.platform_settings_save('{"trial_days": 400}', 'Too long')$$, '22023', null, 'Out of range');
select throws_ok($$select public.platform_settings_save('{"nonsense": 1}', 'What')$$, '22023', null, 'Unknown keys are refused');
select throws_ok($$select public.platform_settings_save('{"trial_days": 10}', '')$$, '22023', null, 'A reason is needed');
select pg_temp.as_user('e');
select is(public.platform_settings_save('{"min_supported_version_code": 5}', 'Force update'), 1, 'The engineer changes app settings');
select throws_ok($$select public.platform_settings_save('{"web_host": "not a domain"}', 'Website is live')$$, '22023',
    'The website address is a domain name, like app.example.org.', 'The website address is a domain name');
select is(public.platform_settings_save('{"web_host": " https://App.Example.test/console "}', 'Website is live'), 1, 'The website address is saved');
reset role;
select is((select value from private.platform_config where key = 'web_host'), 'app.example.test', 'cleaned, where links are made from');
set local role authenticated;
select public.platform_settings_save('{"web_host": ""}', 'Website is off');
reset role;
select is((select count(*)::int from private.platform_config where key = 'web_host'), 0, 'and an empty one takes it away');
set local role authenticated;

-- list
select pg_temp.as_user('b');
select is((public.platform_institutions_list() ->> 'total')::int, 2, 'Both institutions are listed');
select is(public.platform_institutions_list('{"q": "second"}') #>> '{rows,0,name}', 'Second College', 'Search by name');
select is((public.platform_institutions_list('{"trial_ending": true}') ->> 'total')::int, 1, 'Trials ending in 7 days');
select is(public.platform_institutions_list('{"q": "test-one"}') #>> '{rows,0,owner}', 'a•••@test.invalid', 'The owner is masked');
select ok((public.platform_institutions_list('{"q": "test-one"}') #>> '{rows,0,health}')::int <= 70,
    'No app use for 14 days lowers health');
select throws_ok($$select public.platform_institutions_list('{"size": 1000}')$$, '42501', null, 'Export size needs platform.export');

-- notes and history
select lives_ok($$select public.platform_note_add('11111111-1111-4111-8111-111111111111', 'Called the owner about pricing.')$$,
    'A note is added');
reset role;
select private.set_institution_status('11111111-1111-4111-8111-111111111111', 'active', 'Paid');
set local role authenticated;
select pg_temp.as_user('b');
select ok(public.platform_institution_overview('11111111-1111-4111-8111-111111111111') @>
    '{"notes": [{"body": "Called the owner about pricing."}], "status_history": [{"from": "trial", "to": "active", "reason": "Paid"}]}',
    'The overview has the note and the status change');

select * from finish();
rollback;
