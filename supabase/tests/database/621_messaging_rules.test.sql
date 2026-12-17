-- Settings → Communication, first part (D233): the Messaging rules screen, its checks, and the
-- STOP link at the end of promotional SMS.
begin;
create extension if not exists pgtap with schema extensions;
select plan(13);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true)
$$;

-- one number that said STOP
insert into public.contact_consent (contact_point_id, channel, institution_id, status)
values (private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01300000621', true), 'sms',
    '11111111-1111-4111-8111-111111111111', 'opted_out');

create temp table r (name text primary key, v jsonb);
grant all on r to authenticated;
set local role authenticated;

select pg_temp.as_user('c');
select throws_ok($$select public.messaging_rules()$$, '42501', null, 'a counsellor cannot open messaging rules');

select pg_temp.as_user('a');
insert into r values ('open', public.messaging_rules());
select is((select v -> 'policy' -> 'promo_window' ->> 'start' from r where name = 'open'), '09:00', 'the default sending hours show');
select is((select (v ->> 'version')::int from r where name = 'open'), 0, 'never saved: version 0');
select is((select (v -> 'stats' ->> 'opted_out')::int from r where name = 'open'), 1, 'the stopped number is counted');
select ok((select length(v -> 'inbound' ->> 'token') = 32 from r where name = 'open'), 'the reply link is made on first open');

select throws_ok($$select public.messaging_rules_save((select v -> 'policy' from r where name = 'open')
        || '{"promo_window": {"start": "20:00", "end": "09:00", "days": ["sat"]}}', 0)$$,
    '22023', 'End must be after start.', 'a window that ends before it starts is refused');
select throws_ok($$select public.messaging_rules_save((select v -> 'policy' from r where name = 'open')
        || '{"transactional_window": {"start": "09:00", "end": "09:30"}}', 0)$$,
    '22023', 'Sending hours must be at least 1 hour.', 'a window under an hour is refused');
select throws_ok($$select public.messaging_rules_save((select v -> 'policy' from r where name = 'open')
        || '{"keywords": {"stop": ["stop"], "stop_all": ["stop all"], "start": ["Stop"]}}', 0)$$,
    '22023', '"stop" is in two lists. A word can only be in one.', 'a word in two lists is refused');
select throws_ok($$select public.messaging_rules_save((select v -> 'policy' from r where name = 'open')
        || '{"caps": {"sms_promo_day": 99}}', 0)$$,
    '22023', null, 'a limit over 50 is refused');

insert into r values ('saved', public.messaging_rules_save((select v -> 'policy' from r where name = 'open')
    || '{"keywords": {"stop": [" STOP ", "stop", "বন্ধ"], "stop_all": ["stop all"], "start": ["start"]},
         "optout_link_in_promo": true}', 0));
select is((select v -> 'policy' -> 'keywords' -> 'stop' from r where name = 'saved'), '["stop", "বন্ধ"]'::jsonb,
    'stop words are trimmed, lower-cased and kept once');
select is((select (v ->> 'version')::int from r where name = 'saved'), 1, 'saving moves the version on');
select throws_ok($$select public.messaging_rules_save((select v -> 'policy' from r where name = 'open'), 0)$$,
    '40001', null, 'an old version cannot overwrite a newer save');
reset role;
select set_config('request.jwt.claims', '', true);

-- STOP link: a promotional SMS gets it, with the number's own token
insert into private.platform_config (key, value) values ('web_host', 'example.test')
    on conflict (key) do update set value = excluded.value;
insert into public.sms_batches (id, institution_id, audience, message, sender_text, sender_kind)
values ('b0000000-0000-4000-8000-000000000621', '11111111-1111-4111-8111-111111111111', 'test', 'Admission open', 'TEST', 'masking');
insert into public.message_ledger (institution_id, contact_point_id, channel, class, source, send_at)
values ('11111111-1111-4111-8111-111111111111',
    private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01300000622', true), 'sms', 'promotional', 'sms_batch', now());
insert into public.sms_messages (institution_id, batch_id, phone, body, ledger_id)
values ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-000000000621', '01300000622', 'Admission open',
    (select max(id) from public.message_ledger));
select is((select body from public.sms_messages where batch_id = 'b0000000-0000-4000-8000-000000000621'),
    'Admission open Stop: https://example.test/i/test-one/stop/' || (select optout_token from public.contact_points
        where id = private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01300000622', false)),
    'a promotional SMS ends with the STOP link');

select * from finish();
rollback;
