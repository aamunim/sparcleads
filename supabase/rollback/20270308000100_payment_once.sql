-- Rollback: payments without a request id, as before (20270108000100).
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
begin
    if miss is not null then
        raise exception 'Please fill in %.', miss using errcode = '22023';
    end if;
    perform private.check_record_custom(inst, 'payment', p -> 'custom');
    r := private.payment_write(p_lead_id, p - 'custom');
    if p ? 'custom' then
        update public.fee_payments set custom = jsonb_strip_nulls(p -> 'custom') where id = (r ->> 'id')::uuid;
    end if;
    return r;
end
$$;
drop index public.fee_payments_request_key;
alter table public.fee_payments drop column request_id;
