-- Public form spam protection (spec §1.28).
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');

-- a token issued a minute ago, so the fill time is human
create function pg_temp.tok(p_form text default 'public_apply') returns text language sql as $$
    select private.form_token_sign('11111111-1111-4111-8111-111111111111:' || p_form || ':'
        || (extract(epoch from now())::bigint - 60) || ':nonce' || p_form)
$$;
create temp table toks as select pg_temp.tok() as t;
grant select on toks to anon;
create function pg_temp.status_of(p_phone text) returns text language sql as $$
    select status from public.public_form_entries where phone_norm = p_phone
$$;

-- Scorer
select is(private.letter_count('রাহিম'), 5, 'Bangla letters and vowel signs count as letters');
select is((private.form_score('11111111-1111-4111-8111-111111111111', 'public_apply', '{"name": "রাহিম উদ্দিন", "phone": "01711000001"}',
    null, 60, private.form_protection('11111111-1111-4111-8111-111111111111', 'public_apply'))) ->> 'score', '0',
    'a Bangla name is never junk');
select is((private.form_score('11111111-1111-4111-8111-111111111111', 'public_apply', '{"name": "aaaa1", "note": "visit www.spam.xyz"}',
    null, 60, private.form_protection('11111111-1111-4111-8111-111111111111', 'public_apply'))) ->> 'score', '70',
    'a bad name and a link add up');

-- Public page
set local role anon;
select is((public.public_form_info('test-one', 'public_apply')) ->> 'open', 'true', 'the form is open');
select ok((public.public_form_info('test-one', 'public_apply')) ->> 'form_token' like '11111111-%', 'with a signed token');
select is((public.public_form_info('nope', 'public_apply')) ->> 'open', 'false', 'an unknown slug is closed');
select is((public.public_submit('11111111-1111-4111-8111-111111111111:public_apply:1:x.forged', '{"name": "Rahim", "phone": "01711000001"}'))
    ->> 'error', 'expired', 'a forged token is refused');
select is((public.public_submit((public.public_form_info('test-one', 'public_apply')) ->> 'form_token',
    '{"name": "Rahim", "phone": "01711000001"}')) ->> 'ok', 'true', 'filled in under 3 seconds: the usual answer');
reset role;
select is(pg_temp.status_of('01711000001'), 'dropped', 'but dropped');
set local role anon;
select is((public.public_submit((select t from toks), '{"name": "Rahim", "phone": "01711000002"}', 'http://bot')) ->> 'ok', 'true',
    'a filled trap gets the usual answer');
reset role;
select is(pg_temp.status_of('01711000002'), 'dropped', 'and never becomes an entry to review');
set local role anon;
select is(public.public_submit((select t from toks), '{"name": "Karim Hasan", "phone": "01711000003", "consent": true}'), '{"ok": true}'::jsonb,
    'a clean entry is accepted');
reset role;
select is(pg_temp.status_of('01711000003'), 'accepted', 'accepted');
select is(private.consent_status(private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01711000003'), 'sms'), 'opted_in',
    'the ticked consent box is recorded');
set local role anon;
select public.public_submit((select t from toks), '{"name": "Visit www.cheap.xyz now", "phone": "01711000004", "note": "www.cheap.xyz"}');
reset role;
select is(pg_temp.status_of('01711000004'), 'dropped', 'junk is dropped quietly by default');
set local role anon;
select public.public_submit((select t from toks), '{"name": "Karim Hasan", "phone": "01711000005", "note": "see https://x.co"}');
reset role;
select is(pg_temp.status_of('01711000005'), 'held', 'a doubtful entry is held');

-- Blocking
select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
select throws_ok($$select public.block_add('phone', '01711000006')$$, '42501', null, 'a counsellor cannot block');
select throws_ok($$select public.form_entries()$$, '42501', null, 'nor see the form inbox');
select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
select is(public.block_add('phone', '+880 1711-000006'), '01711000006', 'an admin blocks a number');
select is(public.block_import(array['01711000007', 'nope', '01711000008']) -> 'invalid', '[2]'::jsonb, 'an import lists the bad lines');
select is((public.can_message('phone', '01711000006', 'sms', 'transactional')) ->> 'reason', 'blocked',
    'a blocked number is not messaged either');
select is(jsonb_array_length(public.form_entries('held')), 1, 'the inbox shows the held entry');
select is((public.form_entries_review(array[(select id from public.public_form_entries where status = 'held')], 'approve')) ->> 'done', '1',
    'it is approved');
select is((public.form_entries_review(array[(select id from public.public_form_entries where status = 'approved')], 'reject')) #>> '{already,0,status}',
    'approved', 'a second reviewer is told it was already done');

select * from finish();
rollback;
