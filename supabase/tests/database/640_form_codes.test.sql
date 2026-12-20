-- Phone codes on the public forms (D256): the code SMS is queued, SMS readiness is real, a code that cannot
-- go out holds the entry, and the page can ask for a new code.
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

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
-- every entry must give a code
insert into public.form_layouts (institution_id, form_key, layout)
values ('11111111-1111-4111-8111-111111111111', 'public_apply', '{"fields": [], "protection": {"sms_code": "always"}}');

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

-- 1–3. no SMS yet: the entry waits for review, nothing is sent
select is(private.sms_provider_ready('11111111-1111-4111-8111-111111111111'), false, 'SMS is not ready before setup');
select is(public.public_submit(pg_temp.tok(), '{"name": "Rahim Uddin", "phone": "01300000001"}'), '{"ok": true}'::jsonb,
    'without SMS the page just says thanks');
select is((pg_temp.entry('01300000001')).status, 'held', 'the entry is held for review');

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
select is(private.sms_provider_ready('11111111-1111-4111-8111-111111111111'), true, 'SMS is ready once on with a sender');

-- 5–8. a code goes out
create temp table t2 as select pg_temp.tok() as t;
grant select on t2 to anon;
create temp table r (j jsonb);
grant all on r to anon;
set local role anon;
insert into r select public.public_submit((select t from t2), '{"name": "Karim Hasan", "phone": "01300000002"}');
reset role;
select is((select j ->> 'need_code' from r), 'true', 'the page asks for a code');
select is((pg_temp.entry('01300000002')).status, 'pending_code', 'the entry waits for the code');
select is(pg_temp.codes(), 1, 'one code SMS is queued');
select ok((select m.body ~ '^টেস্ট ওয়ান: আপনার কোড [0-9]{6}। ১০ মিনিট কাজ করবে।' and m.phone = '01300000002'
           and m.ledger_id is not null
           from public.sms_messages m join public.sms_batches b on b.id = m.batch_id where b.audience = 'otp'),
    'the Bangla code SMS goes to the number with a ledger row');
insert into k values ('v1', ((select j from r) ->> 'verification_id')::uuid);

-- 9–12. a new code
set local role anon;
select is(public.public_resend_code(pg_temp.s('v1')) ->> 'error', 'wait', 'a new code waits 60 seconds');
reset role;
update public.form_verifications set sent_at = now() - interval '2 minutes' where id = pg_temp.s('v1');
set local role anon;
select is(public.public_resend_code(pg_temp.s('v1')) ->> 'ok', 'true', 'a new code after a minute');
reset role;
select is(pg_temp.codes(), 2, 'the new code SMS is queued');
update public.form_verifications set sent_at = now() - interval '2 minutes' where id = pg_temp.s('v1');
set local role anon;
select public.public_resend_code(pg_temp.s('v1'));
reset role;
update public.form_verifications set sent_at = now() - interval '2 minutes' where id = pg_temp.s('v1');
set local role anon;
select is(public.public_resend_code(pg_temp.s('v1')) ->> 'error', 'code_limit', 'at most 3 codes per entry');
reset role;

-- 13–15. the latest code completes the entry
update public.form_verifications
set code_hash = private.sha256_hex((pg_temp.entry('01300000002')).id::text || ':123456') where id = pg_temp.s('v1');
set local role anon;
select is(public.public_verify_code(pg_temp.s('v1'), '000000') ->> 'error', 'wrong_code', 'a wrong code is refused');
select is(public.public_verify_code(pg_temp.s('v1'), '১২৩৪৫৬') ->> 'ok', 'true', 'the code in Bangla digits works');
reset role;
select is((pg_temp.entry('01300000002')).status, 'accepted', 'the entry is accepted');

-- 16. a closed entry gets no new code
set local role anon;
select is(public.public_resend_code(pg_temp.s('v1')) ->> 'error', 'expired', 'no new code once done');
reset role;

select * from finish();
rollback;
