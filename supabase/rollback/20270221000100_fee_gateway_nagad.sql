-- Undo D322. Institutions that chose it lose online payment until they choose another company.

create or replace function private.gateway_keys(p_gateway text)
returns text[]
language sql
immutable
set search_path = ''
as $$
    select case p_gateway when 'bkash' then array['app_key', 'app_secret', 'username', 'password'] end
$$;

alter table public.payment_attempts drop constraint payment_attempts_ref_check;
alter table public.payment_attempts add constraint payment_attempts_ref_check check (length(ref) <= 120) not valid;
