-- Opted-out CSV export (D298): needs consent.view and data.export, full numbers only with consent.manage, audited.
begin;
create extension if not exists pgtap with schema extensions;
select plan(7);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bina@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111');
insert into public.leads (id, institution_id, name, phone, stage_id) values
    ('1ead0000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Rahim Uddin', '01300000101',
     (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new'));
select private.consent_apply('11111111-1111-4111-8111-111111111111',
    private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01300000101'), 'sms', 'opt_out', 'sms_keyword');
select private.consent_apply('11111111-1111-4111-8111-111111111111',
    private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01300000102'), 'whatsapp', 'opt_out', 'staff_verbal');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true)
$$;

set local role authenticated;

-- the admin can see the list but has no data.export
select pg_temp.as_user('b');
select throws_ok($$select public.optouts_export()$$, '42501', null, 'without data.export the export is refused');

-- the owner
select pg_temp.as_user('a');
select is(jsonb_array_length(public.optouts_export()), 2, 'every opted-out number is exported');
select is(jsonb_array_length(public.optouts_export('sms')), 1, 'the channel filter applies');
select ok((select r ->> 'value' from jsonb_array_elements(public.optouts_export('sms')) r) like '%1300000101',
    'the owner gets the full number');
select is((select r ->> 'lead_name' from jsonb_array_elements(public.optouts_export('sms')) r), 'Rahim Uddin',
    'with the lead''s name');
select throws_ok($$select public.optouts_export('fax')$$, '22023', null, 'an unknown channel is refused');
reset role;
select is((select count(*)::int from public.audit_log where action = 'optouts.export'), 3, 'each export is in the audit log');

select * from finish();
rollback;
