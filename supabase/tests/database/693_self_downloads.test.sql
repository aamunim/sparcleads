-- D333: receipts and letters on the applicant's page, and "Continue your application" after the public form.
begin;
create extension if not exists pgtap with schema extensions;
select plan(20);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, name_bn, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'টেস্ট ওয়ান', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed)
values ('11111111-1111-4111-8111-111111111111', 'sms', true, true)
on conflict (institution_id, module_key) do update set enabled = true, plan_allowed = true;
-- the sample range (0130000…) is never messaged; here it stands for real numbers
create or replace function public.is_fake_mobile(p_mobile text) returns boolean language sql immutable set search_path = '' as $$ select false $$;
insert into public.form_layouts (institution_id, form_key, layout)
values ('11111111-1111-4111-8111-111111111111', 'public_apply', '{"fields": []}');

create function pg_temp.tok() returns text language sql as $$
    select private.form_token_sign('11111111-1111-4111-8111-111111111111:public_apply:'
        || (extract(epoch from now())::bigint - 60) || ':nonce' || gen_random_uuid())
$$;
create temp table k (name text primary key, id uuid);
grant all on k to authenticated, anon;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to anon, authenticated;
create function pg_temp.entry(p_phone text) returns public.public_form_entries language sql as $$
    select * from public.public_form_entries where phone_norm = p_phone order by created_at desc limit 1
$$;
create function pg_temp.codes() returns integer language sql as $$
    select count(*)::int from public.sms_messages m join public.sms_batches b on b.id = m.batch_id where b.audience = 'otp'
$$;

insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed)
select '11111111-1111-4111-8111-111111111111', x, true, true from unnest(array['self_service', 'fees']) x
on conflict (institution_id, module_key) do update set enabled = true, plan_allowed = true;
create function pg_temp.send(p_phone text, p_more jsonb default '{}', p_trap text default null) returns text language sql as $$
    select public.public_submit(pg_temp.tok(), jsonb_build_object('name', 'Rahim Uddin', 'phone', p_phone) || p_more, p_trap) ->> 'continue' $$;
select is(pg_temp.send('01300000001'), null, 'without SMS nobody could get a code, so no link');
-- 4. set up SMS
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-4000-8000-00000000000a',
    'session_id', '5e550000-0000-4000-8000-00000000000a', 'role', 'authenticated', 'aal', 'aal1')::text, true);
set local role authenticated;
insert into k values ('p1', public.sms_provider_save(null, '{"name": "Bulk SMS", "send_url": "https://sms.example/send?key={api_key}&from={sender_id}&to={number}&text={message}",
    "api_key": "secret-key-1234", "is_active": true}'));
select public.sms_sender_save(null, jsonb_build_object('provider_id', pg_temp.s('p1'), 'sender_id', 'SPARC',
    'kind', 'masking', 'is_default', true));
select public.set_setting('sms', '{"enabled": true, "send": {"all": false, "roles": ["admin"], "user_ids": []}, "per_minute": 60}', 0);
reset role;

-- a new number, a known one and a bot get the same kind of answer
create temp table t (name text primary key, v text);
grant all on t to authenticated, anon;
insert into t values ('new', pg_temp.send('01300000002'));
select ok((select v from t where name = 'new') ~ '^[A-Za-z0-9_-]{43}$', 'a new applicant can go on');
insert into k select 'l2', lead_id from public.self_service_links;
set local role authenticated;
insert into t values ('staff', public.self_link_issue(pg_temp.s('l2')) ->> 'token');
reset role;
insert into t values ('again', pg_temp.send('01300000002'));
select ok((select v from t where name = 'again') ~ '^[A-Za-z0-9_-]{43}$', 'and somebody whose number is known');
insert into t values ('bot', pg_temp.send('01300000003', '{}', 'filled'));
select ok((select v from t where name = 'bot') ~ '^[A-Za-z0-9_-]{43}$', 'a bot cannot see that it was refused');
set local role anon;
select is(public.self_info((select v from t where name = 'bot')), '{"active": false}'::jsonb, 'but its link opens nothing');
select is(public.self_info((select v from t where name = 'staff')) ->> 'first_name', 'Rahim', 'the link the office sent still works');
select ok(not (public.self_info((select v from t where name = 'again')) ?| array['first_name', 'counsellor', 'course', 'steps', 'papers_missing']),
    'before the code nothing about the lead');
select is(public.self_info((select v from t where name = 'again')) ->> 'need_code', 'true', 'only that a code is needed');
select is(public.self_info((select v from t where name = 'again')) -> 'targets', '[{"key": "t1", "masked": "013•••••002"}]'::jsonb, 'to the number typed on the form');
select is(public.self_request_otp((select v from t where name = 'again'), 't1') ->> 'ok', 'true', 'the code goes out');
reset role;
select is((select count(*)::int from public.sms_messages where body like '%/a/%'), 0, 'no SMS with the link unless switched on');
insert into private.platform_config (key, value) values ('web_host', 'app.example.org') on conflict (key) do update set value = excluded.value;
insert into public.app_settings (institution_id, key, value) values ('11111111-1111-4111-8111-111111111111', 'self_service', '{"continue_sms": true}');
insert into t values ('sms', pg_temp.send('01300000004'));
select is((select phone from public.sms_messages where body like '%https://app.example.org/a/' || (select v from t where name = 'sms')), '01300000004', 'switched on: it goes by SMS too');
update public.app_settings set value = '{"continue_on": false}' where key = 'self_service';
select is(pg_temp.send('01300000005'), null, 'and the whole thing can be off');
select is(public.self_link_status(pg_temp.s('l2')) ->> 'from_form', 'false', 'staff see their own link');

-- documents
insert into public.self_service_sessions (institution_id, link_id, session_hash, expires_at)
select institution_id, id, private.sha256_hex('sess'), now() + interval '1 day' from public.self_service_links
where token_hash = private.sha256_hex((select v from t where name = 'staff'));
insert into public.fee_payments (id, institution_id, lead_id, kind, amount, method, receipt_no) values
    ('fa000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', pg_temp.s('l2'), 'payment', 1500, 'Cash', 'R-7');
insert into public.issued_documents (institution_id, doc_type, number, lead_id, verify_token, status) values
    ('11111111-1111-4111-8111-111111111111', 'offer_letter', 'O-1', pg_temp.s('l2'), private.random_token(), 'valid'),
    ('11111111-1111-4111-8111-111111111111', 'waitlist_letter', 'W-1', pg_temp.s('l2'), private.random_token(), 'void');
set local role anon;
create function pg_temp.docs(p_sess text) returns jsonb language sql as $$ select public.self_info((select v from t where name = 'staff'), p_sess) -> 'documents' $$;
select is(pg_temp.docs(null), null, 'not before the code');
select is((select jsonb_agg(d ->> 'number' order by d ->> 'number') from jsonb_array_elements(pg_temp.docs('sess')) d), '["O-1", "R-7"]'::jsonb, 'the receipt and the letter, not the void one');
insert into t select 'r', d ->> 'key' from jsonb_array_elements(pg_temp.docs('sess')) d where d ->> 'type' = 'receipt';
select is(public.self_document((select v from t where name = 'staff'), 'wrong', (select v from t where name = 'r')), null, 'needs the unlocked browser');
select is(public.self_document((select v from t where name = 'staff'), 'sess', (select v from t where name = 'r')) -> 'values' ->> 'amount', '1500.00', 'the receipt opens');
select is(public.self_document((select v from t where name = 'staff'), 'sess', 'nope'), null, 'nothing under another key');
reset role;
select is((select count(*)::int from public.issued_documents where payment_id is not null), 1, 'the receipt got its verify code once');

select * from finish();
rollback;
