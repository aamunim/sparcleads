-- The public opt-out page behind the STOP link (D294, §1.25.5 item 3): /i/<slug>/stop/<token>.
-- optout_page now says which kind of contact the link is for, shows it masked and tells whether it is
-- already stopped. optout_page_submit picks the channels by that kind: an email link stops email
-- (before, it stopped SMS), a number stops SMS, and "stop all" on a number also stops WhatsApp, on the
-- number itself and on its WhatsApp contact when there is one.

create or replace function public.optout_page(p_token text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    -- only the institution's name, the masked contact and its stop state are revealed
    select jsonb_build_object(
        'institution', i.name,
        'slug', i.slug,
        'kind', case when p.kind = 'email' then 'email' else 'phone' end,
        'masked', case
            when p.value_norm is null then null
            when p.kind = 'email' then left(p.value_norm, 1) || '•••@' || split_part(p.value_norm, '@', 2)
            else '••••••••' || right(p.value_norm, 3)
        end,
        'status', nullif(private.consent_status(p.id,
            case p.kind when 'email' then 'email' when 'wa' then 'whatsapp' else 'sms' end), 'unknown'))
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
    wa uuid;
    main text;
    ch text;
begin
    select p.* into pt from public.contact_points p join public.institutions i on i.id = p.institution_id
    where p.optout_token = p_token and i.status not in ('deleting', 'deleted');
    if pt.id is null then
        return false;
    end if;
    -- at most 10 page events per contact per hour
    if (select count(*) from public.consent_events where contact_point_id = pt.id and method = 'optout_page'
        and created_at > now() - interval '1 hour') >= 10 then
        raise exception 'Too many tries. Try again later.' using errcode = '54000';
    end if;
    main := case pt.kind when 'email' then 'email' when 'wa' then 'whatsapp' else 'sms' end;
    foreach ch in array case when p_all and pt.kind = 'phone' then array['sms', 'whatsapp'] else array[main] end loop
        perform private.consent_apply(pt.institution_id, pt.id, ch, case when p_all then 'opt_out_all' else 'opt_out' end,
            'optout_page', null, null, null, p_ip_hash, p_user_agent);
    end loop;
    if p_all and pt.kind = 'phone' and pt.value_norm is not null then
        wa := private.contact_point(pt.institution_id, 'wa', pt.value_norm, false);
        if wa is not null then
            perform private.consent_apply(pt.institution_id, wa, 'whatsapp', 'opt_out_all', 'optout_page', null, null, null,
                p_ip_hash, p_user_agent);
        end if;
    end if;
    return true;
end
$$;
