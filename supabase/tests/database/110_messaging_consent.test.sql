-- Messaging consent, opt-out, caps and sending hours (spec §1.25).
begin;
create extension if not exists pgtap with schema extensions;
select plan(30);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');

-- Keywords
select is(private.keyword_norm('  STOP!! '), 'stop', 'keywords are trimmed, lowercased, without punctuation');
select is((select action from private.keyword_match('11111111-1111-4111-8111-111111111111', 'Stop all.')), 'stop_all',
    'the longest keyword wins');
select is((select action from private.keyword_match('11111111-1111-4111-8111-111111111111', 'বন্ধ করুন')), 'stop',
    'a Bangla keyword followed by words matches');
select ok(not exists (select 1 from private.keyword_match('11111111-1111-4111-8111-111111111111', 'please stop calling my son')),
    'a keyword inside a longer message does not');

-- Staff record consent
select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
select is((public.consent_record('phone', '01711-000001', array['sms', 'whatsapp'], 'opt_out', 'staff_verbal')) #>> '{status,sms}',
    'opted_out', 'a counsellor records a stop');
select throws_ok($$select public.consent_record('phone', '01711000002', array['sms'], 'opt_in', 'staff_verbal')$$, '42501', null,
    'but not an agreement');
select throws_ok($$select public.consent_get('phone', '01711000001')$$, '42501', null, 'nor sees the consent card');

select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
select is((public.consent_record('phone', '01711000002', array['sms'], 'opt_in', 'staff_written')) #>> '{status,sms}',
    'opted_in', 'an admin records an agreement');
select throws_ok($$select public.consent_record('phone', '01711000001', array['sms'], 'opt_in', 'staff_verbal')$$, '22023', null,
    'lifting a stop needs a written note');
select is((public.consent_record('phone', '01711000001', array['sms'], 'opt_in', 'staff_written', 'Signed form, 2 Dec')) #>> '{status,sms}',
    'opted_in', 'with it, the stop is lifted');
select is(jsonb_array_length((public.consent_get('phone', '01711000001')) -> 'history'), 3, 'the card shows every change');
select is((public.can_message('phone', '01711000003', 'sms', 'promotional', '2026-12-02 04:00Z')) ->> 'allow', 'true',
    'an unknown number may get promotional SMS by default');

-- Incoming STOP
reset role;
insert into public.inbound_channels (institution_id, channel, token) values ('11111111-1111-4111-8111-111111111111', 'sms', 'tok-sms-one');
select throws_ok($$select public.inbound_receive('wrong', 'sms', '01711000004', 'STOP', 'p1')$$, '42501', null, 'a wrong link is refused');
select is((public.inbound_receive('tok-sms-one', 'sms', '+8801711000004', 'STOP', 'p1')) ->> 'action', 'opt_out', 'STOP is read');
select is((public.inbound_receive('tok-sms-one', 'sms', '+8801711000004', 'STOP', 'p1')) ->> 'duplicate', 'true',
    'the same provider message counts once');
select is((select count(*)::int from public.message_ledger where class = 'optout_confirm'), 1, 'one confirmation is queued');
select is((public.inbound_receive('tok-sms-one', 'sms', '01711000004', 'stop', 'p2')) ->> 'confirm', null,
    'and no second one within 24 hours');
select is(private.consent_status(private.contact_point('11111111-1111-4111-8111-111111111111', 'wa', '01711000004'), 'whatsapp'),
    'opted_out', 'an SMS stop also stops WhatsApp to that number');
select is((private.consent_apply('11111111-1111-4111-8111-111111111111',
    private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01711000004'), 'sms', 'opt_in', 'public_form')) ->> 'applied',
    'false', 'a form tick never lifts a stop');
select throws_ok($$delete from public.consent_events$$, '42501', null, 'the consent history is append-only');

-- The gate
select is((private.can_message('11111111-1111-4111-8111-111111111111',
    private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01711000004'), 'sms', 'promotional', '2026-12-02 04:00Z')) ->> 'reason',
    'opted_out', 'a stopped number gets no promotional SMS');
select is((private.can_message('11111111-1111-4111-8111-111111111111',
    private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01711000004'), 'sms', 'transactional', '2026-12-02 04:00Z')) ->> 'allow',
    'true', 'but still gets transactional ones by default');
select is(((private.can_message('11111111-1111-4111-8111-111111111111',
    private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01711000005'), 'sms', 'promotional', '2026-12-02 15:30Z')) ->> 'not_before')::timestamptz,
    '2026-12-03 03:00:00+00'::timestamptz, 'at 21:30 a promotional SMS waits for 09:00 the next day');
select is(((private.can_message('11111111-1111-4111-8111-111111111111',
    private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01711000005'), 'sms', 'promotional', '2026-12-04 04:00Z')) ->> 'not_before')::timestamptz,
    '2026-12-05 03:00:00+00'::timestamptz, 'Friday is off for promotional messages');
select is((private.message_reserve('11111111-1111-4111-8111-111111111111',
    private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01711000005'), 'sms', 'promotional', 'sms_batch', 'b1', null,
    '2026-12-02 04:00Z')) ->> 'allow', 'true', 'the first campaign of the day is reserved');
select is((private.message_reserve('11111111-1111-4111-8111-111111111111',
    private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01711000005'), 'sms', 'promotional', 'sms_batch', 'b2', null,
    '2026-12-02 05:00Z')) ->> 'reason', 'freq_cap', 'the second is capped');
select is((select count(*)::int from public.send_suppressions where reason = 'freq_cap'), 1, 'and counted');
insert into public.app_settings (institution_id, key, value)
values ('11111111-1111-4111-8111-111111111111', 'messaging_policy',
    jsonb_set(jsonb_set((select default_value from public.setting_definitions where key = 'messaging_policy'),
        '{promo_requires_opt_in,sms}', 'true'), '{freq_cap_action}', '"defer"'));
select is((private.can_message('11111111-1111-4111-8111-111111111111',
    private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01711000006'), 'sms', 'promotional', '2026-12-02 04:00Z')) ->> 'reason',
    'no_consent', 'with opt-in required, an unknown number gets no promotional SMS');
select is((private.can_message('11111111-1111-4111-8111-111111111111',
    private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01711000002'), 'sms', 'promotional', '2026-12-02 04:00Z')) ->> 'allow',
    'true', 'an agreed number does');
select is((private.can_message('11111111-1111-4111-8111-111111111111',
    private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01300000001'), 'sms', 'transactional', '2026-12-02 04:00Z')) ->> 'reason',
    'blocked', 'the fake demo range is never messaged');

select * from finish();
rollback;
