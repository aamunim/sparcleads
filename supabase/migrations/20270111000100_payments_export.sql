-- D261: the payments of a date range as a table, for the Collection screen's export (CSV, Excel, PDF):
-- one row per payment or refund, voided ones marked, with a column for each own payment field (D258).

-- The own payment fields a payments export carries, in column order.
create or replace function private.export_payment_defs(p_institution_id uuid)
returns table (n bigint, key text, def public.custom_field_defs)
language sql
stable
security definer
set search_path = ''
as $$
    select row_number() over (order by d.sort, d.created_at, d.key), d.key, d
    from public.custom_field_defs d
    where d.institution_id = p_institution_id and d.entity = 'payment' and d.archived_at is null
      and d.type not in ('file', 'photo', 'signature', 'formula', 'reference')
$$;

-- Payments from p_from to p_to (institution days), newest first, at most 5,000; `more` when there are others.
-- Cells: day and time, receipt, lead, phone, kind, amount (refunds negative), method, transaction ID,
-- college receipt, course, received by, voided (with the reason), note, then the own fields as text.
create or replace function public.collection_payments(p_from date, p_to date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text;
    total integer;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if not (private.fee_admin(inst, auth.uid()) or public.has_permission('payments.manage')) then
        raise exception 'Only admins and people who manage payments can see the collection.' using errcode = '42501';
    end if;
    if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 366 then
        raise exception 'Choose dates up to a year apart.' using errcode = '22023';
    end if;
    tz := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    select count(*) into total from public.fee_payments f
    where f.institution_id = inst and (f.paid_at at time zone tz)::date between p_from and p_to;
    return jsonb_build_object(
        'columns', coalesce((select jsonb_agg(jsonb_build_object('key', d.key, 'label_en', (d.def).label_en,
                'label_bn', (d.def).label_bn) order by d.n)
            from private.export_payment_defs(inst) d), '[]'),
        'more', total > 5000,
        'rows', coalesce((
            select jsonb_agg(jsonb_build_array(
                to_char(x.paid_at at time zone tz, 'YYYY-MM-DD HH24:MI'), x.receipt_no, l.name, l.phone, x.kind,
                case when x.kind = 'refund' then -x.amount else x.amount end, x.method, x.txn_id, x.college_receipt_no,
                c.name, case when x.received_by is null then 'Online' else nullif(btrim(pr.full_name), '') end,
                case when x.voided_at is not null then 'Void' || coalesce(': ' || x.void_reason, '') end, x.note)
                || coalesce((select jsonb_agg(to_jsonb(private.field_text(d.def, x.custom -> d.key)) order by d.n)
                             from private.export_payment_defs(inst) d), '[]')
                order by x.paid_at desc, x.receipt_no)
            from (select * from public.fee_payments f
                  where f.institution_id = inst and (f.paid_at at time zone tz)::date between p_from and p_to
                  order by f.paid_at desc, f.receipt_no limit 5000) x
            join public.leads l on l.id = x.lead_id
            left join public.courses c on c.id = x.course_id
            left join public.profiles pr on pr.id = x.received_by), '[]'));
end
$$;

revoke all on function private.export_payment_defs(uuid) from public, anon, authenticated;
revoke execute on function public.collection_payments(date, date) from public, anon;
grant execute on function public.collection_payments(date, date) to authenticated;
