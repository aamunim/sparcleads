-- Rollback of D294: the opt-out page functions as in 20261202000600_messaging_consent.sql.

create or replace function public.optout_page(p_token text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    -- only the institution's name is revealed
    select jsonb_build_object('institution', i.name)
    from public.contact_points p join public.institutions i on i.id = p.institution_id
    where p.optout_token = p_token and i.status not in ('deleting', 'deleted')
$$;

create or replace function public.optout_page_submit(p_token text, p_all boolean, p_ip_hash text default null, p_user_agent text default null)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    pt public.contact_points;
    ch text;
begin
    select * into pt from public.contact_points where optout_token = p_token;
    if pt.id is null then
        return false;
    end if;
    -- at most 10 page events per number per hour
    if (select count(*) from public.consent_events where contact_point_id = pt.id and method = 'optout_page'
        and created_at > now() - interval '1 hour') >= 10 then
        raise exception 'Too many tries. Try again later.' using errcode = '54000';
    end if;
    foreach ch in array case when p_all then array['sms', 'whatsapp', 'email'] else array['sms'] end loop
        perform private.consent_apply(pt.institution_id, pt.id, ch, case when p_all then 'opt_out_all' else 'opt_out' end,
            'optout_page', null, null, null, p_ip_hash, p_user_agent);
    end loop;
    return true;
end
$$;
