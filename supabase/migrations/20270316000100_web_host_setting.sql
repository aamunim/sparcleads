-- The website's address in the console's settings (D364). Every link the server puts in an SMS or email (feedback, the
-- applicant's page, STOP, unsubscribe) is made from private.platform_config.web_host, which could be set only by hand in SQL.

create or replace function private.platform_setting_keys()
returns table (key text, grp text, kind text)
language sql
immutable
set search_path = ''
as $$
    values ('billing', 'billing', 'billing'),
           ('trial_days', 'billing', 'days'),
           ('trial_grace_days', 'billing', 'days'),
           ('grace_days', 'billing', 'days'),
           ('read_only_days', 'billing', 'days'),
           ('pending_deletion_days', 'billing', 'days'),
           ('past_due_days', 'billing', 'days'),
           ('proration', 'billing', 'proration'),
           ('credit_expiry_months', 'billing', 'months'),
           ('low_balance_pct', 'billing', 'percent'),
           ('duplicate_payment', 'billing', 'duplicate'),
           ('web_host', 'app', 'host'),
           ('self_serve_signup', 'app', 'boolean'),
           ('max_institutions_per_person', 'app', 'count'),
           ('min_supported_version_code', 'app', 'version'),
           ('min_push_version_code', 'app', 'version')
$$;

create or replace function private.platform_setting_clean(p_key text, p_kind text, p jsonb)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
    n numeric;
    lo numeric;
    hi numeric;
    g jsonb;
    h text;
begin
    if p_kind in ('days', 'months', 'percent', 'count', 'version') then
        if jsonb_typeof(p) <> 'number' then
            raise exception '% must be a number.', p_key using errcode = '22023';
        end if;
        n := (p #>> '{}')::numeric;
        lo := case when p_kind in ('version', 'count', 'months') then 1 else 0 end;
        hi := case p_kind when 'days' then 365 when 'months' then 120 when 'percent' then 100 when 'count' then 100 else 100000000 end;
        if n <> trunc(n) or n < lo or n > hi then
            raise exception '% is out of range.', p_key using errcode = '22023';
        end if;
        return to_jsonb(n::int);
    elsif p_kind = 'boolean' then
        if jsonb_typeof(p) <> 'boolean' then
            raise exception '% must be on or off.', p_key using errcode = '22023';
        end if;
        return p;
    elsif p_kind = 'host' then
        h := lower(regexp_replace(btrim(coalesce(p #>> '{}', '')), '^https?://|/.*$', '', 'gi'));
        if h <> '' and (h !~ '^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$' or length(h) > 200) then
            raise exception 'The website address is a domain name, like app.example.org.' using errcode = '22023';
        end if;
        return to_jsonb(h);
    elsif p_kind = 'proration' then
        if p #>> '{}' not in ('day_based', 'none') then
            raise exception 'Proration is day_based or none.' using errcode = '22023';
        end if;
        return p;
    elsif p_kind = 'duplicate' then
        if p #>> '{}' not in ('credit', 'refund') then
            raise exception 'A second payment is kept as credit or refunded.' using errcode = '22023';
        end if;
        return p;
    elsif p_kind = 'billing' then
        if jsonb_typeof(p) <> 'object' then
            raise exception 'Billing settings are an object.' using errcode = '22023';
        end if;
        n := coalesce((p ->> 'vat_pct')::numeric, 0);
        if n < 0 or n > 50 then
            raise exception 'VAT is between 0 and 50 %%.' using errcode = '22023';
        end if;
        g := (select coalesce(jsonb_agg(distinct x), '[]') from jsonb_array_elements_text(coalesce(p -> 'gateways', '[]')) x
              where x in ('bkash', 'nagad', 'sslcommerz'));
        if length(coalesce(p ->> 'bank', '')) > 1000 then
            raise exception 'Bank details are at most 1000 characters.' using errcode = '22023';
        end if;
        return jsonb_strip_nulls(jsonb_build_object(
            'vat_pct', round(n, 2),
            'vat_text', left(nullif(btrim(p ->> 'vat_text'), ''), 200),
            'seller', jsonb_strip_nulls(jsonb_build_object(
                'name', left(nullif(btrim(p #>> '{seller,name}'), ''), 160),
                'address', left(nullif(btrim(p #>> '{seller,address}'), ''), 300),
                'bin', left(nullif(btrim(p #>> '{seller,bin}'), ''), 30),
                'email', left(nullif(btrim(p #>> '{seller,email}'), ''), 120),
                'phone', left(nullif(btrim(p #>> '{seller,phone}'), ''), 20))),
            'bank', nullif(btrim(p ->> 'bank'), ''),
            'gateways', g));
    end if;
    raise exception 'Unknown setting %.', p_key using errcode = '22023';
end
$$;

-- the server's own copy, which the links are made from
create or replace function private.platform_web_host()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if coalesce(new.value #>> '{}', '') = '' then
        delete from private.platform_config where key = 'web_host';
    else
        insert into private.platform_config (key, value) values ('web_host', new.value #>> '{}')
        on conflict (key) do update set value = excluded.value;
    end if;
    return new;
end
$$;
revoke execute on function private.platform_web_host() from public, anon, authenticated;
create trigger platform_config_web_host after insert or update of value on public.platform_config
    for each row when (new.key = 'web_host') execute function private.platform_web_host();

-- one set by hand before stays, and shows on the page
insert into public.platform_config (key, value)
select 'web_host', to_jsonb(value) from private.platform_config where key = 'web_host'
on conflict (key) do nothing;
