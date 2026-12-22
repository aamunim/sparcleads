-- Undo D325. Leads that came from Facebook stay; the connected Pages and their settings are lost.
do $$
begin
    if to_regnamespace('cron') is not null and exists (select 1 from cron.job where jobname = 'facebook-leads') then
        perform cron.unschedule('facebook-leads');
    end if;
end
$$;

create or replace function private.leads_before_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    mobiles text[];
    extra text[];
    e text;
    other_numbers text[] := '{}';
    pol jsonb;
    st public.pipeline_stages;
    system_write boolean := auth.uid() is null or current_setting('app.lead_system_write', true) = 'on';
begin
    -- 1. split phones: the Phone box keeps the first mobile, the next goes to Alt, more to extra
    if new.phone is not null and new.phone !~ '^01[3-9][0-9]{8}$' then
        mobiles := public.bd_mobiles(new.phone);
        if cardinality(mobiles) > 0 then
            new.phone := mobiles[1];
            if cardinality(mobiles) > 1 then
                if new.alt_phone is null or btrim(new.alt_phone) = '' then
                    new.alt_phone := mobiles[2];
                    new.extra_phones := new.extra_phones || mobiles[3:];
                else
                    new.extra_phones := new.extra_phones || mobiles[2:];
                end if;
            end if;
        else
            other_numbers := other_numbers || new.phone;
            new.phone := null;
        end if;
    end if;
    -- 2. clean everything
    new.name := regexp_replace(btrim(new.name), '\s+', ' ', 'g');
    if new.name = '' then
        raise exception 'Lead name is required' using errcode = '23514';
    end if;
    new.phone := nullif(public.normalize_bd_phone(new.phone), '');
    new.alt_phone := nullif(public.normalize_bd_phone(new.alt_phone), '');
    new.guardian_phone := nullif(public.normalize_bd_phone(new.guardian_phone), '');
    new.whatsapp_number := public.normalize_wa_number(new.whatsapp_number);
    new.whatsapp_username := nullif(lower(regexp_replace(btrim(coalesce(new.whatsapp_username, '')), '^@', '')), '');
    new.email := nullif(lower(btrim(coalesce(new.email, ''))), '');
    if new.whatsapp_number is not null and new.whatsapp_number !~ '^(01[3-9][0-9]{8}|\+[1-9][0-9]{7,14})$' then
        raise exception 'Not a valid WhatsApp number. Other countries: start with + and the country code.' using errcode = '22023';
    end if;
    if new.whatsapp_username is not null and new.whatsapp_username !~ '^(?=.*[a-z])[a-z0-9._]{3,35}$' then
        raise exception '3–35 letters, numbers, "." or "_".' using errcode = '22023';
    end if;
    extra := '{}';
    foreach e in array coalesce(new.extra_phones, '{}') loop
        e := public.bd_mobile(e);
        if e is not null and e is distinct from new.phone and e is distinct from new.alt_phone and not e = any (extra) then
            extra := extra || e;
        end if;
    end loop;
    new.extra_phones := extra;
    new.extra_phones_text := nullif(array_to_string(extra, ' '), '');
    if cardinality(other_numbers) > 0 then
        new.notes := concat_ws(E'\n\n', new.notes, 'Other number: ' || array_to_string(other_numbers, ', '));
    end if;
    if new.phone is null and new.whatsapp_number is null and new.whatsapp_username is null then
        raise exception 'A phone number, WhatsApp number or WhatsApp username is required' using errcode = '23514';
    end if;
    -- 3. hashes for the caller card and call-log matching
    new.phone_hash := case when new.phone is not null then private.sha256_hex(new.phone) end;
    new.alt_phone_hash := case when new.alt_phone is not null then private.sha256_hex(new.alt_phone) end;
    new.extra_phone_hashes := array(select private.sha256_hex(x) from unnest(new.extra_phones) x);
    -- 4. custom values follow the field definitions (§1.10)
    if tg_op = 'INSERT' or new.custom is distinct from old.custom then
        perform private.check_custom_values(new.institution_id, 'lead', new.custom);
    end if;
    -- 5. stage: default, must be this institution's and fit the pipeline course
    if new.stage_id is null then
        select id into new.stage_id from public.pipeline_stages
        where institution_id = new.institution_id and is_active and kind = 'open'
          and (course_ids is null or new.pipeline_course_id = any (course_ids))
        order by (key = 'new') desc, sort_order limit 1;
    end if;
    select * into st from public.pipeline_stages where id = new.stage_id and institution_id = new.institution_id;
    if st.id is null then
        raise exception 'Unknown stage.' using errcode = '22023';
    end if;
    if st.course_ids is not null and new.pipeline_course_id is not null and not new.pipeline_course_id = any (st.course_ids) then
        raise exception 'This stage is not part of the lead''s course pipeline.' using errcode = '22023';
    end if;
    if st.kind <> 'open' then
        new.closed_at := coalesce(case when tg_op = 'UPDATE' and old.stage_id = new.stage_id then old.closed_at end, now());
    else
        new.closed_at := null;
    end if;
    if tg_op = 'INSERT' then
        new.created_by := case when system_write then new.created_by else auth.uid() end;
        new.created_at := now();
        new.version := 1;
    else
        -- 6. what never changes, and the source lock
        if new.created_by is distinct from old.created_by or new.created_at <> old.created_at
           or new.institution_id <> old.institution_id then
            raise exception 'Who added a lead and when cannot change.' using errcode = '42501';
        end if;
        if old.source_id is not null and new.source_id is distinct from old.source_id and not system_write
           and not public.has_permission('leads.edit_all') then
            raise exception 'The original source of a lead cannot be changed' using errcode = '42501';
        end if;
        if (new.deleted_at is distinct from old.deleted_at) and not system_write and not public.has_permission('leads.delete') then
            raise exception 'You do not have permission to delete or restore leads.' using errcode = '42501';
        end if;
        -- a score-only write does not count as a change
        if (to_jsonb(new) - array['score', 'score_reasons', 'score_at', 'updated_at', 'version'])
           is distinct from (to_jsonb(old) - array['score', 'score_reasons', 'score_at', 'updated_at', 'version']) then
            new.updated_at := now();
            new.version := old.version + 1;
        end if;
    end if;
    return new;
end
$$;

drop function public.facebook_lead_save(text, jsonb);
drop function private.outside_lead_save(uuid, jsonb, text, uuid, uuid, text, uuid, text, text);
drop function public.facebook_lead_failed(text, text, boolean);
drop function public.facebook_page_done(text, text, text, boolean, jsonb);
drop function public.facebook_claim();
drop function public.facebook_events(jsonb);
drop function public.facebook_form_save(text, jsonb);
drop function public.facebook_page_do(text, text);
drop function public.facebook_page_connect(text, text);
drop function public.facebook_connect_code(text);
drop function public.facebook_connect_back(text, jsonb);
drop function public.facebook_connect_open(text);
drop function public.facebook_connect_start();
drop function public.facebook_get();
drop function private.fb_broken(text, text);
drop function private.fb_admin();
drop function private.fb_kick(boolean);
drop table private.fb_leads;
drop table private.fb_forms;
drop table private.fb_pages;
drop table private.fb_connect;
