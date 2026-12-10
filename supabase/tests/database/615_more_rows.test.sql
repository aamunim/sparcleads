-- More tab rows (D227): my push status, push health, What's new list, list design, opted out with the lead, form inbox count.
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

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
insert into public.push_devices (user_id, device_id, device_label, permission, has_token)
values ('b0000000-0000-4000-8000-00000000000b', 'dev-b', 'Redmi Note 12', 'denied', false);
insert into public.notifications (institution_id, user_id, kind, title, push_status, created_at) values
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'test', 'Test', 'no_device', now() - interval '1 hour'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'test', 'Test', 'failed', now() - interval '10 minutes');
insert into public.leads (id, institution_id, name, phone, stage_id) values
    ('1ead0000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Rahim Uddin', '01300000101',
     (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new'));
select private.consent_apply('11111111-1111-4111-8111-111111111111',
    private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01300000101'), 'sms', 'opt_out', 'sms_keyword');
insert into public.public_form_entries (institution_id, form_key, fields, phone_norm, status) values
    ('11111111-1111-4111-8111-111111111111', 'public_apply', '{"name": "Mahin"}', '01300000121', 'held'),
    ('11111111-1111-4111-8111-111111111111', 'public_apply', '{"name": "Test"}', '01300000199', 'dropped');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true)
$$;

set local role authenticated;

-- my own status (the counsellor)
select pg_temp.as_user('b');
select is((public.my_push_status() -> 'last' ->> 'status'), 'failed', 'my last notification is the newest one sent');
select is(jsonb_array_length(public.my_push_status() -> 'devices'), 1, 'my phone is listed');
select is((public.my_push_status() -> 'devices' -> 0 ->> 'permission'), 'denied', 'with its permission');
select throws_ok($$select public.push_health()$$, '42501', null, 'a counsellor cannot see push health');
select is(public.form_entries_held_count(), null, 'a counsellor gets no form inbox count');

-- list design
select lives_ok($$select public.set_my_list_design('classic')$$, 'the list design is saved');
select is(public.my_profile() ->> 'list_design', 'classic', 'my profile reads it back');
select throws_ok($$select public.set_my_list_design('fancy')$$, '22023', null, 'an unknown design is refused');

-- What's new
select ok(jsonb_array_length(public.whats_new_list(1)) >= 2, 'What''s new lists the entries');
select is(public.whats_new_list(1) -> 0 ->> 'seen', 'false', 'nothing is seen yet');
select public.mark_seen('whats_new:more-tools');
select is((select e ->> 'seen' from jsonb_array_elements(public.whats_new_list(1)) e where e ->> 'key' = 'more-tools'), 'true',
    'a seen entry is marked');

-- the admin
select pg_temp.as_user('a');
select is(jsonb_array_length(public.push_health()), 2, 'push health has a row per active member');
select is((select r -> 'week' ->> 'failed' from jsonb_array_elements(public.push_health()) r
           where r ->> 'user_id' = 'b0000000-0000-4000-8000-00000000000b'), '1', 'with the 7-day counts');
select is(public.form_entries_held_count(), 1, 'the form inbox count is the held entries');
select is(public.optouts_list() -> 0 ->> 'lead_name', 'Rahim Uddin', 'an opted-out number names its lead');
select is(public.optouts_list() -> 0 ->> 'channel', 'sms', 'with the channel');

select * from finish();
rollback;
