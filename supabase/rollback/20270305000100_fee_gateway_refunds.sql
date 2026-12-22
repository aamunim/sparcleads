-- Rollback of D335 (run on a copy first). Refunds that are still open are forgotten: look at them first.
create or replace function public.record_refund(p_lead_id uuid, p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    v_amount numeric := (p ->> 'amount')::numeric;
    v_method text := nullif(btrim(coalesce(p ->> 'method', '')), '');
    v_reason text := nullif(left(btrim(coalesce(p ->> 'reason', '')), 300), '');
    v_txn text := nullif(left(btrim(coalesce(p ->> 'txn_id', '')), 60), '');
    v_paid numeric;
    v_course uuid;
    v_no text;
    v_id uuid;
    v_flow public.approval_flows;
begin
    if not public.can_void_payment() and not private.approval_replaying() then
        raise exception 'You can''t give refunds.' using errcode = '42501';
    end if;
    l := private.fee_lead(p_lead_id);
    if private.stage_kind(l.stage_id) = 'won' then
        raise exception 'The student is still admitted. Cancel the admission first, or void a wrong payment.' using errcode = '55000';
    end if;
    v_paid := private.lead_paid(l.id);
    if v_paid <= 0 then
        raise exception 'Nothing left to return.' using errcode = '55000';
    end if;
    if v_amount is null or v_amount <= 0 then
        raise exception 'Please type the amount.' using errcode = '22023';
    end if;
    if v_amount > v_paid then
        raise exception 'That is more than was paid (৳%).', v_paid using errcode = '22023';
    end if;
    if v_method is null then
        raise exception 'Please choose how it was returned.' using errcode = '22023';
    end if;
    if v_reason is null then
        raise exception 'Please write why.' using errcode = '22023';
    end if;
    v_flow := private.approval_flow_for(inst, 'refund', v_amount, null);
    if v_flow.id is not null then
        return private.approval_open(v_flow, 'refund', null, l.id, p, 'Refund ৳' || v_amount || ' · ' || l.name, v_amount, null);
    end if;
    select p2.course_id into v_course from public.fee_payments p2
    where p2.lead_id = l.id and p2.kind = 'payment' and p2.voided_at is null order by p2.paid_at desc limit 1;
    v_no := private.next_receipt(inst, 'refund', now());
    insert into public.fee_payments (institution_id, lead_id, course_id, kind, receipt_no, amount, method, txn_id, note, received_by)
    values (inst, l.id, v_course, 'refund', v_no, v_amount, v_method, v_txn, v_reason, auth.uid())
    returning id into v_id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'payment_refunded', jsonb_build_object('payment_id', v_id, 'receipt_no', v_no,
        'amount', v_amount, 'method', v_method, 'reason', v_reason));
    perform private.refresh_lead_fee(l.id);
    return jsonb_build_object('id', v_id, 'receipt_no', v_no, 'paid', v_paid - v_amount);
end
$$;

create or replace function public.void_payment(p_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    pay public.fee_payments;
    v_reason text := nullif(left(btrim(coalesce(p_reason, '')), 300), '');
begin
    if not public.can_void_payment() then
        raise exception 'You can''t void payments.' using errcode = '42501';
    end if;
    select * into pay from public.fee_payments where id = p_id and institution_id = inst;
    if pay.id is null then
        raise exception 'Payment not found.' using errcode = 'P0002';
    end if;
    perform private.fee_lead(pay.lead_id);
    select * into pay from public.fee_payments where id = p_id for update;
    if pay.voided_at is not null then
        raise exception 'This payment is already void.' using errcode = '55000';
    end if;
    if v_reason is null then
        raise exception 'Please write why.' using errcode = '22023';
    end if;
    if pay.kind = 'payment' and private.lead_paid(pay.lead_id) - pay.amount < 0 then
        raise exception 'Part of this money was already returned. Void the refund first.' using errcode = '55000';
    end if;
    update public.fee_payments set voided_at = now(), voided_by = auth.uid(), void_reason = v_reason where id = pay.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, pay.lead_id, auth.uid(), 'payment_voided', jsonb_build_object('payment_id', pay.id,
        'receipt_no', pay.receipt_no, 'amount', pay.amount, 'reason', v_reason));
    perform private.refresh_lead_fee(pay.lead_id);
end
$$;

create or replace function private.billing_worker_kick(p_force boolean default false)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    url text;
    secret text;
begin
    if not p_force and not exists (select 1 from private.gateway_refunds where status in ('queued', 'working'))
        and not exists (select 1 from private.gateway_pending()) then
        return 'idle';
    end if;
    if to_regclass('vault.decrypted_secrets') is not null then
        execute 'select max(decrypted_secret) filter (where name = ''project_url''),
                        max(decrypted_secret) filter (where name = ''push_send_secret'')
                 from vault.decrypted_secrets where name in (''project_url'', ''push_send_secret'')'
            into url, secret;
    end if;
    if url is null or secret is null or to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') is null then
        return 'no_worker';
    end if;
    execute 'select net.http_post(url := $1, body := ''{}''::jsonb,
                 headers := jsonb_build_object(''content-type'', ''application/json'', ''x-worker-secret'', $2),
                 timeout_milliseconds := 5000)'
        using rtrim(url, '/') || '/functions/v1/billing-worker', secret;
    return 'kicked';
end
$$;

create or replace function public.fee_gateway_get()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.fee_gateway_admin();
    g jsonb := private.gateway_cfg(inst);
begin
    return jsonb_build_object(
        'provider', g ->> 'provider', 'label', g ->> 'label', 'live', coalesce((g ->> 'live')::boolean, false),
        'link_hours', coalesce((g ->> 'link_hours')::int, 72), 'ready', private.fee_gateway_ready(inst),
        'can_edit', public.can_write(), 'module_on', private.module_enabled(inst, 'online_payment'),
        'gateways', (select jsonb_agg(jsonb_build_object('key', p, 'name', private.gateway_label(jsonb_build_object('provider', p)),
                'fields', to_jsonb(private.gateway_keys(p)),
                'hint', (select x.hint from private.fee_gateway_keys x where x.tenant_id = inst and x.gateway = p)) order by o)
            from unnest(array['bkash', 'nagad', 'sslcommerz']) with ordinality u(p, o) where private.gateway_keys(p) is not null),
        'recent', coalesce((select jsonb_agg(jsonb_build_object('at', a.created_at, 'lead_id', a.lead_id, 'lead', a.lead, 'amount', a.amount,
                'status', a.status, 'reason', a.reason, 'live', a.live) order by a.created_at desc)
            from (select x.*, l.id as lead_id, l.name as lead from public.payment_attempts x join public.payment_links k on k.id = x.link_id
                  join public.leads l on l.id = k.lead_id where x.institution_id = inst order by x.created_at desc limit 20) a), '[]'));
end
$$;

drop function public.fee_refund_done(uuid, text, text, text);
drop function public.fee_refund_claim(integer);
drop function public.fee_refund_info(uuid);
drop function public.fee_refund_resolve(uuid, boolean, text);
drop function private.fee_refund_close(uuid, text, text, text);
drop function public.fee_attempt_refund(uuid, text);
drop function private.fee_refund_of(uuid);
drop function private.fee_refund_json(private.fee_gateway_refunds);
drop function private.fee_attempt_loose(uuid);
drop function private.fee_refund_send(public.payment_attempts, uuid, uuid, numeric, text);
drop function private.fee_refund_check(uuid, uuid, uuid, numeric);
drop function private.fee_refund_left(uuid);
drop function private.fee_refund_free(uuid);
drop table private.fee_gateway_refunds;
