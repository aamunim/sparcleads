-- The payments export of the Collection screen (D261): one row per payment with the own payment fields.
begin;
create extension if not exists pgtap with schema extensions;
select plan(6);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
select set_config('request.jwt.claims', '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
insert into k values ('l1', public.create_lead('{"name": "Ayaan", "phone": "01300000061"}', '{}'));

select public.save_field('payment', 'paid_by', 'dropdown', 'Paid by', 'কে দিলেন',
    '{"options": [{"key": "father", "label_en": "Father", "label_bn": "বাবা"}]}');
reset role;
insert into public.fee_payments (institution_id, lead_id, kind, receipt_no, amount, method, paid_at, custom) values
    ('11111111-1111-4111-8111-111111111111', (select id from k where name = 'l1'), 'payment', 'R-0001', 5000, 'Cash',
     '2026-12-10 05:00+00', '{"paid_by": "father"}'),
    ('11111111-1111-4111-8111-111111111111', (select id from k where name = 'l1'), 'refund', 'RF-0001', 500, 'Cash',
     '2026-12-11 05:00+00', '{}'),
    ('11111111-1111-4111-8111-111111111111', (select id from k where name = 'l1'), 'payment', 'R-0002', 900, 'bKash',
     '2026-11-01 05:00+00', '{}');
update public.fee_payments set voided_at = now(), void_reason = 'Typed twice' where receipt_no = 'RF-0001';
set local role authenticated;

-- 1. the own payment field is a column
select is(public.collection_payments('2026-12-01', '2026-12-31') -> 'columns',
    '[{"key": "paid_by", "label_en": "Paid by", "label_bn": "কে দিলেন"}]'::jsonb, 'the own payment field is a column');

-- 2–3. only the range, newest first
select is(jsonb_array_length(public.collection_payments('2026-12-01', '2026-12-31') -> 'rows'), 2, 'two payments in December');
select is(public.collection_payments('2026-12-01', '2026-12-31') -> 'rows' -> 0 ->> 1, 'RF-0001', 'newest first');

-- 4–5. the cells
select is(public.collection_payments('2026-12-01', '2026-12-31') -> 'rows' -> 1,
    '["2026-12-10 11:00", "R-0001", "Ayaan", "01300000061", "payment", 5000.00, "Cash", null, null, null, "Online", null, null, "Father"]'::jsonb,
    'a payment row with its own value by label');
select is(public.collection_payments('2026-12-01', '2026-12-31') -> 'rows' -> 0 -> 5, '-500.00'::jsonb, 'a refund is negative');

-- 6. a year at most
select throws_ok($$ select public.collection_payments('2025-01-01', '2026-12-31') $$, '22023', 'Choose dates up to a year apart.',
    'a year at most');
select * from finish();
rollback;
