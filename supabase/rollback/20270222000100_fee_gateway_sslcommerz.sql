-- Undo D323. Institutions that chose it lose online payment until they choose another company.

create or replace function private.gateway_keys(p_gateway text)
returns text[]
language sql
immutable
set search_path = ''
as $$
    select case p_gateway when 'bkash' then array['app_key', 'app_secret', 'username', 'password']
        when 'nagad' then array['merchant_id', 'public_key', 'private_key'] end
$$;
