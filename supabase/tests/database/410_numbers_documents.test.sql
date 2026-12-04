-- Number patterns (§3.15) and documents with the verify page (§3.16).
begin;
create extension if not exists pgtap with schema extensions;
select plan(22);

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

create temp table k (name text primary key, id uuid, t text);
grant all on k to authenticated, anon;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
create function pg_temp.t(p text) returns text language sql as $$ select t from k where name = p $$;
grant execute on function pg_temp.s(text), pg_temp.t(text) to authenticated, anon;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create function pg_temp.yy() returns text language sql as $$ select to_char(now() at time zone 'Asia/Dhaka', 'YY') $$;
grant execute on function pg_temp.yy() to authenticated;

insert into public.courses (institution_id, name) values ('11111111-1111-4111-8111-111111111111', 'HSC Science');
insert into k (name, id) select 'course', id from public.courses where name = 'HSC Science';
insert into public.course_fees (institution_id, course_id, name, amount, sort_order) values
    ('11111111-1111-4111-8111-111111111111', (select id from k where name = 'course'), 'Admission fee', 10000, 1);

select is(private.luhn_digit('7992739871'), '3', 'the Luhn check digit');
set local role authenticated;

-- ---------------------------------------------------------------- patterns
select pg_temp.as_user('c');
select throws_ok($$select public.number_pattern_save('receipt', '{"pattern": "R-{0000}"}')$$, '42501',
    'Only an admin can change number patterns.', 'admins set the patterns');
select pg_temp.as_user('a');
select throws_ok($$select public.number_pattern_save('receipt', '{"pattern": "R-{YY}"}')$$, '22023',
    'A pattern needs exactly one counter like {0000}.', 'a pattern without a counter is refused');
select throws_ok($$select public.number_pattern_save('receipt', '{"pattern": "R-{FOO}-{000}"}')$$, '22023',
    'Unknown part in the pattern: {FOO}.', 'unknown parts are named');
select throws_ok($$select public.number_pattern_save('receipt', '{"pattern": "R{000}", "reserved": [[5, 9], [8, 12]]}')$$, '22023',
    'Reserved ranges must not overlap.', 'reserved ranges must not overlap');
select is(public.number_preview('receipt', '{"pattern": "R{YY}-{000}", "start_value": 5, "reserved": [[6, 7]]}') -> 'next',
    jsonb_build_array('R' || pg_temp.yy() || '-005', 'R' || pg_temp.yy() || '-008', 'R' || pg_temp.yy() || '-009',
        'R' || pg_temp.yy() || '-010', 'R' || pg_temp.yy() || '-011'), 'the preview skips the reserved numbers');
select lives_ok($$select public.number_pattern_save('receipt', '{"pattern": "R{YY}-{000}{CHECK}", "start_value": 5, "reserved": [[6, 7]]}')$$,
    'saved');
insert into k (name, t) select 'first', (public.number_patterns_list() -> 'rows' -> 0 -> 'next') ->> 0;
select is((public.number_patterns_list() -> 'rows' -> 0 -> 'next') ->> 0, pg_temp.t('first'), 'a preview counts nothing');
select ok(pg_temp.t('first') ~ ('^R' || pg_temp.yy() || '-005[0-9]$'), 'a check digit at the end');

-- the real receipt takes the first previewed number
select pg_temp.as_user('c');
insert into k (name, id) values ('l1', public.create_lead('{"name": "Rahim Uddin", "phone": "01300000091"}', array[pg_temp.s('course')]));
select public.start_negotiation(pg_temp.s('l1'), pg_temp.s('course'));
insert into k (name, id) values ('p1', (public.record_payment(pg_temp.s('l1'), '{"amount": 500, "method": "Cash"}') ->> 'id')::uuid);
select is((select receipt_no from public.fee_payments where id = pg_temp.s('p1')), pg_temp.t('first'), 'preview, then the same number');

-- ---------------------------------------------------------------- documents
select pg_temp.as_user('a');
select throws_ok($$select public.document_template_save('receipt', 'en', '{"page": "A5", "blocks": [{"type": "text", "text": "Hi {foo}"}]}')$$,
    '22023', 'Unknown variable {foo}.', 'an unknown variable blocks publishing');
select is(public.document_template_save('receipt', 'en', '{"page": "80mm", "blocks": [{"type": "header"},
    {"type": "text", "text": "Received ৳{amount} from {name}"}, {"type": "qr"}]}'), 1, 'published');

select pg_temp.as_user('c');
insert into k (name, id, t) select 'doc', (r ->> 'id')::uuid, r ->> 'verify_token'
from (select public.document_issue('receipt', pg_temp.s('l1'), pg_temp.s('p1'), 'en') as r) x;
select is((public.document_issue('receipt', pg_temp.s('l1'), pg_temp.s('p1'), 'en') ->> 'id')::uuid, pg_temp.s('doc'),
    'printing again gives the same document');
select is(public.document_issue('receipt', pg_temp.s('l1'), pg_temp.s('p1'), 'en') -> 'template' ->> 'page', '80mm',
    'the published template');
select is(public.document_issue('receipt', pg_temp.s('l1'), pg_temp.s('p1'), 'en') -> 'values' ->> 'amount', '500.00',
    'with the values');
select is(public.document_issue('offer_letter', pg_temp.s('l1')) ->> 'number',
    'OFR-' || to_char(now() at time zone 'Asia/Dhaka', 'YYYY') || '-0001', 'a letter takes its own built-in number');
select is(public.document_issue('offer_letter', pg_temp.s('l1'), null, 'bn') -> 'template' -> 'blocks' -> 1 ->> 'text',
    'ভর্তির প্রস্তাবপত্র', 'a built-in Bangla layout');
select throws_ok($$select public.document_issue('admission_confirmation', pg_temp.s('l1'))$$, '55000',
    'This lead is not admitted.', 'confirmation only after admission');

-- the public verify page
set local role anon;
select is(public.verify_document(pg_temp.t('doc')) ->> 'status', 'valid', 'verified');
select is(public.verify_document(pg_temp.t('doc')) ->> 'initial', 'R', 'only the name initial');
select is(public.verify_document('x' || repeat('y', 40)), null, 'an unknown token is not verified');
set local role authenticated;

-- a voided payment voids its receipt
select pg_temp.as_user('a');
select public.void_payment(pg_temp.s('p1'), 'Typed wrong');
set local role anon;
select is(public.verify_document(pg_temp.t('doc')) ->> 'status', 'void', 'void on the verify page');

select * from finish();
rollback;
