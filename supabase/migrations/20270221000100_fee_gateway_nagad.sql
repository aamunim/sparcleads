-- D322: institutions can connect their Nagad merchant account.

-- Nagad's payment numbers are long.
alter table public.payment_attempts drop constraint payment_attempts_ref_check;
alter table public.payment_attempts add constraint payment_attempts_ref_check check (length(ref) <= 200);

create or replace function private.gateway_keys(p_gateway text)
returns text[]
language sql
immutable
set search_path = ''
as $$
    select case p_gateway when 'bkash' then array['app_key', 'app_secret', 'username', 'password']
        when 'nagad' then array['merchant_id', 'public_key', 'private_key'] end
$$;
