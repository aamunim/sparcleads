-- Lead card designer: the setting and the extra facts (D307).
begin;
create extension if not exists pgtap with schema extensions;
select plan(11);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'owner@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true)
$$;

insert into public.custom_field_defs (institution_id, entity, key, type, label_en, label_bn, show_on_card, is_sensitive) values
    ('11111111-1111-4111-8111-111111111111', 'lead', 'ssc_gpa', 'decimal', 'SSC GPA', 'SSC GPA', true, false),
    ('11111111-1111-4111-8111-111111111111', 'lead', 'secret', 'text', 'Secret', 'Secret', true, true),
    ('11111111-1111-4111-8111-111111111111', 'lead', 'hidden', 'text', 'Hidden', 'Hidden', false, false),
    ('11111111-1111-4111-8111-111111111111', 'lead', 'other', 'text', 'Other', 'Other', true, false);

-- before anyone signs in, so the given owner stays (a new lead's owner is otherwise set by the assignment rules)
insert into public.leads (id, institution_id, name, phone, stage_id, created_by, assigned_to, custom, fee_status)
select v.id, i.id, v.name, v.phone,
    (select s.id from public.pipeline_stages s where s.institution_id = i.id and s.kind = 'open' order by s.sort_order limit 1),
    'b0000000-0000-4000-8000-00000000000b', v.owner,
    '{"ssc_gpa": 4.5, "secret": "x", "hidden": "y", "other": "z"}', 'negotiating'
from public.institutions i, (values
    ('c0000000-0000-4000-8000-000000000001'::uuid, 'Mine', '01300000001', 'a0000000-0000-4000-8000-00000000000a'::uuid),
    ('c0000000-0000-4000-8000-000000000002'::uuid, 'Not mine', '01300000002', 'b0000000-0000-4000-8000-00000000000b'::uuid)) v (id, name, phone, owner)
where i.id = '11111111-1111-4111-8111-111111111111';
insert into public.lead_guardians (institution_id, lead_id, name, is_primary) values
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-000000000001', 'Abdul Karim', true);

select pg_temp.as_user('b');
set local role authenticated;
select lives_ok($$select public.set_setting('lead_card_design', '{"facts": ["guardian", "field:ssc_gpa", "field:secret", "field:hidden"],
    "badges": [{"when": "fee", "is": "negotiating", "color": "amber", "text": "Fee talk"}], "actions": ["call", "note", "next_call"]}', 0)$$,
    'an admin saves a design');
select throws_ok($$select public.set_setting('lead_card_design', '{"facts": ["course", "source", "phone", "fee", "added"], "badges": [], "actions": []}', 1)$$,
    '22023', null, 'at most four facts');
select throws_ok($$select public.set_setting('lead_card_design', '{"facts": [], "badges": [], "actions": ["call", "sms", "note", "whatsapp"]}', 1)$$,
    '22023', null, 'at most three buttons');
select throws_ok($$select public.set_setting('lead_card_design', '{"facts": ["nid"], "badges": [], "actions": []}', 1)$$,
    '22023', null, 'only known facts');
select is(jsonb_array_length(public.lead_card_facts(array['c0000000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-000000000002']::uuid[])), 2,
    'the owner gets both leads');

select pg_temp.as_user('a');
select throws_ok($$select public.set_setting('lead_card_design', '{"facts": [], "badges": [], "actions": []}', 1)$$, '42501', null,
    'a counsellor cannot change it');
create temp table f as select public.lead_card_facts(array['c0000000-0000-4000-8000-000000000001',
    'c0000000-0000-4000-8000-000000000002']::uuid[]) as j;
select is((select jsonb_array_length(j) from f), 1, 'a lead the person cannot see is left out');
select is((select j -> 0 ->> 'guardian' from f), 'Abdul Karim', 'the main guardian');
select is((select j -> 0 ->> 'fee' from f), 'negotiating', 'the fee status');
select is((select j -> 0 -> 'custom' from f), '{"ssc_gpa": 4.5}'::jsonb,
    'only fields in the design, shown on cards and not sensitive');

reset role;
select set_config('request.jwt.claims', '{}', true);
set local role authenticated;
select throws_ok($$select public.lead_card_facts('{}')$$, '42501', null, 'members only');

select * from finish();
rollback;
