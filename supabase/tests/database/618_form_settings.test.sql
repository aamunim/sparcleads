-- Settings → Forms (D230): layouts with built-in and custom fields, protection checks, the junk test,
-- custom fields on the public page and on the lead made from an entry.
begin;
create extension if not exists pgtap with schema extensions;
select plan(13);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bina@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true)
$$;

set local role authenticated;
select pg_temp.as_user('a');
select public.save_field('lead', 'ssc_gpa', 'decimal', 'SSC GPA', 'এসএসসি জিপিএ');
select public.save_field('lead', 'hostel', 'yes_no', 'Needs hostel', 'হোস্টেল লাগবে');

select is(public.publish_form('add_lead', null, '{"sections": [{"fields": [{"key": "name", "required": true},
    {"key": "phone", "required": true}, {"key": "email", "hidden": true}, {"key": "workplace", "hidden": true},
    {"key": "ssc_gpa", "required": true}]}]}', 0), 1, 'a lead form with built-in and custom fields is published');
select is((public.forms_overview() -> 0 ->> 'hidden')::int, 2, 'the overview counts the hidden fields');
select throws_ok($$select public.publish_form('add_lead', null, '{"sections": [{"fields": [{"key": "name"}, {"key": "phone"},
    {"key": "favourite_food"}]}]}', 1)$$, '22023', null, 'an unknown field is refused');
select throws_ok($$select public.publish_form('add_lead', null, '{"sections": [{"fields": [{"key": "name"}, {"key": "phone"}]}],
    "protection": {"junk_from": 80}}', 1)$$, '22023', null, 'an app form has no protection settings');
select throws_ok($$select public.publish_form('public_apply', null, '{"sections": [{"fields": [{"key": "name"}, {"key": "phone"}]}],
    "protection": {"doubtful_from": 50, "junk_from": 40}}', 0)$$, '22023', null, 'junk must be above doubtful');
select throws_ok($$select public.publish_form('public_apply', null, '{"sections": [{"fields": [{"key": "name"}, {"key": "phone"}]}],
    "protection": {"sms_code": "always"}}', 0)$$, '22023', null, 'phone codes need an SMS company');

select is(public.publish_form('public_apply', null, '{"sections": [{"fields": [{"key": "name", "required": true},
    {"key": "phone", "required": true}, {"key": "ssc_gpa", "required": true}, {"key": "hostel", "hidden": true}]}],
    "protection": {"junk_from": 60}, "texts": {"thanks_bn": "ধন্যবাদ!"}}', 0), 1, 'the public form is published');
select is(public.form_settings('public_apply') -> 'protection' ->> 'junk_from', '60', 'settings show the saved protection');
select is(public.form_protection_test('public_apply', '{"name": "aaaa1234", "note": "see www.win-prize.xyz"}') ->> 'verdict',
    'junk', 'a bad name and a link score as junk');
select is((public.form_protection_test('public_apply', '{"name": "Tasnim", "phone": "01300000456"}') ->> 'score')::int, 0,
    'a clean entry scores nothing');
select is(jsonb_array_length(public.public_form_info('test-one', 'public_apply') -> 'custom_fields'), 1,
    'the public page gets the shown custom field only');

reset role;
insert into public.public_form_entries (id, institution_id, form_key, fields, phone_norm, score, reasons, status)
values ('e0000000-0000-4000-8000-00000000000e', '11111111-1111-4111-8111-111111111111', 'public_apply',
    '{"name": "Tasnim Rahman", "phone": "01300000456", "custom": {"ssc_gpa": 4.5, "hostel": true, "other": "x"}}',
    '01300000456', 0, '{}', 'accepted');
select private.form_entry_accepted('e0000000-0000-4000-8000-00000000000e');
select is((select custom from public.leads where phone = '01300000456'),
    '{"ssc_gpa": 4.5}'::jsonb, 'the lead keeps the shown custom field and drops the others');

set local role authenticated;
select pg_temp.as_user('b');
select throws_ok($$select public.form_settings('add_lead')$$, '42501', null, 'a counsellor cannot open form settings');

select * from finish();
rollback;
