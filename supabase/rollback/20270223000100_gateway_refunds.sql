-- Undo D324. Refunds already made keep their credit notes; the list of refunds sent to a gateway is lost.
do $$
begin
    if to_regnamespace('cron') is not null and exists (select 1 from cron.job where jobname = 'billing-worker') then
        perform cron.unschedule('billing-worker');
    end if;
end
$$;

create or replace function public.platform_payment_refund(p_payment uuid, p_amount numeric, p_reason text, p_reference text default null)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    p public.billing_payments;
    refunded numeric;
    cn text;
begin
    if not public.has_platform_permission('platform.billing') then
        raise exception 'You don''t have permission to refund.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then
        raise exception 'Write a reason.' using errcode = '22023';
    end if;
    select * into p from public.billing_payments where id = p_payment for update;
    if p.id is null or p.status not in ('succeeded', 'refunded') then
        raise exception 'Only a received payment can be refunded.' using errcode = '22023';
    end if;
    select coalesce(sum(amount), 0) into refunded from public.credit_notes where payment_id = p.id and kind = 'refund';
    if coalesce(p_amount, 0) <= 0 or p_amount > p.amount - refunded then
        raise exception 'At most ৳% can be refunded.', p.amount - refunded using errcode = '22023';
    end if;
    insert into public.credit_notes (institution_id, number, invoice_id, payment_id, kind, amount, reason, via, reference, created_by)
    values (p.institution_id, private.credit_note_number(), p.invoice_id, p.id, 'refund', p_amount, left(btrim(p_reason), 300),
            'manual', left(nullif(btrim(p_reference), ''), 100), auth.uid())
    returning number into cn;
    if refunded + p_amount >= p.amount then
        update public.billing_payments set status = 'refunded' where id = p.id;
    end if;
    perform private.platform_audit_write('billing.refund', p.institution_id, btrim(p_reason), null,
        jsonb_build_object('payment', p.id, 'credit_note', cn, 'amount', p_amount, 'reference', p_reference));
    return cn;
end
$$;

create or replace function public.platform_invoices(p_status text default null, p_institution uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.billing') then
        raise exception 'You don''t have permission to see billing.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(private.invoice_json(i) || jsonb_build_object('institution_id', i.institution_id,
                'institution', (select name from public.institutions where id = i.institution_id),
                'page_path', '/billing/' || i.pay_token,
                'slips', i.slips,
                'payments', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'method', p.method, 'amount', p.amount, 'status', p.status,
                    'reference', p.gateway_ref, 'duplicate', p.duplicate,
                    'refunded', (select coalesce(sum(c.amount), 0) from public.credit_notes c where c.payment_id = p.id))
                    order by p.created_at), '[]') from public.billing_payments p where p.invoice_id = i.id))
                order by i.created_at desc), '[]')
            from (select * from public.invoices where (p_status is null or status = p_status)
                    and (p_institution is null or institution_id = p_institution) order by created_at desc limit 200) i);
end
$$;

drop function public.gateway_pending_claim(integer);
drop function public.gateway_refund_done(uuid, text, text, text);
drop function public.gateway_refund_claim(integer);
drop function public.platform_gateway_refund_resolve(uuid, boolean, text, text);
drop function private.gateway_refund_close(uuid, text, text, text);
drop function public.platform_gateway_refund(uuid, numeric, text);
drop function private.billing_worker_kick(boolean);
drop function private.gateway_pending();
drop table private.gateway_asks;
drop table private.gateway_refunds;
