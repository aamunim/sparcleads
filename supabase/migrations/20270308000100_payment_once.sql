-- The same payment sent twice is taken once (D346): the website sends a request id with every payment.
-- A lost answer on a slow line must not take the money, or give a receipt number, a second time.
alter table public.fee_payments add column request_id uuid;
create unique index fee_payments_request_key on public.fee_payments (institution_id, request_id) where request_id is not null;

create or replace function public.record_payment(p_lead_id uuid, p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    miss text := private.form_missing(inst, 'payment', p);
    r jsonb;
    v_request uuid := (p ->> 'request_id')::uuid;
    old public.fee_payments;
begin
    if v_request is not null then
        -- two of the same at once: the second waits here and then finds the first
        perform pg_advisory_xact_lock(hashtextextended('payment:' || inst::text || v_request::text, 0));
        select * into old from public.fee_payments where institution_id = inst and request_id = v_request;
        if old.id is not null then
            if old.lead_id <> p_lead_id or old.received_by is distinct from auth.uid() or not public.can_take_payment() then
                raise exception 'You can''t take payments.' using errcode = '42501';
            end if;
            return jsonb_build_object('id', old.id, 'receipt_no', old.receipt_no,
                'due', (select l.fee_due from public.leads l where l.id = old.lead_id));
        end if;
    end if;
    if miss is not null then
        raise exception 'Please fill in %.', miss using errcode = '22023';
    end if;
    perform private.check_record_custom(inst, 'payment', p -> 'custom');
    r := private.payment_write(p_lead_id, p - 'custom' - 'request_id');
    if p ? 'custom' then
        update public.fee_payments set custom = jsonb_strip_nulls(p -> 'custom') where id = (r ->> 'id')::uuid;
    end if;
    if v_request is not null then
        update public.fee_payments set request_id = v_request where id = (r ->> 'id')::uuid;
    end if;
    return r;
end
$$;
