-- Form sections and conditional fields (D255): publish checks, the public page, values a public entry keeps.
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-4000-8000-00000000000a',
    'session_id', '5e550000-0000-4000-8000-00000000000a', 'role', 'authenticated', 'aal', 'aal1')::text, true);

select public.save_field('lead', 'class', 'dropdown', 'Class', 'শ্রেণি',
    '{"options": [{"key": "c9", "label_en": "Nine", "label_bn": "নবম"}, {"key": "c10", "label_en": "Ten", "label_bn": "দশম"},
                  {"key": "c6", "label_en": "Six", "label_bn": "ষষ্ঠ"}]}');
select public.save_field('lead', 'group_name', 'text', 'Group', 'বিভাগ');
select public.save_field('lead', 'hostel', 'yes_no', 'Needs hostel', 'হোস্টেল লাগবে');
select public.save_field('lead', 'room', 'text', 'Room type', 'রুমের ধরন');

-- a section of own fields, with conditions on a choice field and on yes / no
select is(public.publish_form('add_lead', null, '{"sections": [
    {"fields": [{"key": "name", "required": true}, {"key": "phone", "required": true}, {"key": "rating"}, {"key": "class"}]},
    {"title_bn": "পড়াশোনা", "title_en": "Study", "collapsed": true, "fields": [
        {"key": "group_name", "required": true, "show_if": {"key": "class", "values": ["c9", "c10"]}},
        {"key": "hostel", "show_if": {"key": "rating", "values": ["hot"]}},
        {"key": "room", "show_if": {"key": "hostel", "values": ["true"]}}]}],
    "clear_hidden_on_save": true}', 0), 1, 'a form with a section and conditions is published');

select throws_ok($$select public.publish_form('add_lead', null, '{"sections": [{"fields": [{"key": "name"}, {"key": "phone"}]},
    {"fields": [{"key": "group_name"}]}]}', 1)$$, '22023', 'Give section 2 a title.', 'a later section needs a title');
select throws_ok($$select public.publish_form('add_lead', null, '{"sections": [{"fields": [{"key": "name"}, {"key": "phone"}]},
    {"title_en": "More", "fields": [{"key": "email"}]}]}', 1)$$, '22023', 'Built-in fields stay in the first section.',
    'built-in fields stay in the first section');
select throws_ok($$select public.publish_form('add_lead', null, '{"sections": [{"fields": [{"key": "name"}, {"key": "phone"},
    {"key": "class"}, {"key": "group_name", "show_if": {"key": "class", "values": ["c12"]}}]}]}', 1)$$, '22023', null,
    'an unknown choice is refused');
select throws_ok($$select public.publish_form('add_lead', null, '{"sections": [{"fields": [{"key": "name"}, {"key": "phone"},
    {"key": "room"}, {"key": "group_name", "show_if": {"key": "room", "values": ["big"]}}]}]}', 1)$$, '22023', null,
    'a text field cannot drive a condition');
select throws_ok($$select public.publish_form('add_lead', null, '{"sections": [{"fields": [{"key": "name"}, {"key": "phone"},
    {"key": "class", "hidden": true}, {"key": "group_name", "show_if": {"key": "class", "values": ["c9"]}}]}]}', 1)$$, '22023', null,
    'the driving field must be shown');
select throws_ok($$select public.publish_form('add_lead', null, '{"sections": [{"fields": [{"key": "name"}, {"key": "phone"},
    {"key": "email", "show_if": {"key": "rating", "values": ["hot"]}}]}]}', 1)$$, '22023', null,
    'built-in fields have no conditions');
select throws_ok($$select public.publish_form('add_lead', null, '{"sections": [{"fields": [{"key": "name"}, {"key": "phone"},
    {"key": "class"}, {"key": "hostel", "show_if": {"key": "class", "values": ["c9"]}},
    {"key": "room", "show_if": {"key": "hostel", "values": ["true"]}}]}]}', 1)$$, '22023', null,
    'a condition cannot use a field that has its own condition');
select throws_ok($$select public.publish_form('add_lead', null, '{"sections": [{"fields": [{"key": "name"}, {"key": "phone"},
    {"key": "class"}]}], "clear_hidden_on_save": "yes"}', 1)$$, '22023', null, 'clear hidden answers is yes or no');

-- the public form: fields carry their condition and section
select is(public.publish_form('public_apply', null, '{"sections": [
    {"fields": [{"key": "name", "required": true}, {"key": "phone", "required": true}, {"key": "class"}]},
    {"title_bn": "পড়াশোনা", "fields": [{"key": "group_name", "show_if": {"key": "class", "values": ["c9", "c10"]}},
        {"key": "hostel"}]}]}', 0), 1, 'the public form with a section is published');
select is(public.public_form_info('test-one', 'public_apply') -> 'custom_fields' -> 1 -> 'show_if',
    '{"key": "class", "values": ["c9", "c10"]}'::jsonb, 'the page gets the condition');
select is(public.public_form_info('test-one', 'public_apply') -> 'custom_fields' -> 1 ->> 'section_bn', 'পড়াশোনা',
    'the page gets the section title');

reset role;
select is(private.form_custom_values('11111111-1111-4111-8111-111111111111', 'public_apply',
    '{"class": "c6", "group_name": "Science", "hostel": true}'), '{"class": "c6", "hostel": true}'::jsonb,
    'an answer the condition does not show is dropped');
select is(private.form_custom_values('11111111-1111-4111-8111-111111111111', 'public_apply',
    '{"class": "c10", "group_name": "Science"}'), '{"class": "c10", "group_name": "Science"}'::jsonb,
    'an answer the condition shows is kept');

select * from finish();
rollback;
