-- Rollback for 20261205001200_referral_links.sql: drops referral links and restores the 1-I2 form
-- info and the 2-A accepted-entry hook.
drop trigger if exists referrer_events_merged on public.referrer_events;
drop function if exists public.public_refer_open(text, text);
drop function if exists public.public_form_info(text, text, text);
drop function if exists public.referral_links_of(uuid);
drop function if exists public.referral_link_make(uuid, jsonb);
drop function if exists private.referral_link_counts(uuid, text);
drop function if exists private.referrer_events_merged();
drop function if exists private.referrer_info_line(uuid);
drop function if exists private.referral_link_resolve(uuid, text);
drop function if exists private.referral_links_on(uuid);
drop function if exists private.referral_link_code_new();
drop table if exists public.referral_link_opens;
drop table if exists public.referral_links;

-- The public page loads the form and a signed token: institution, form, issued time, nonce (2 h).
create or replace function public.public_form_info(p_slug text, p_form_key text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst public.institutions;
    prot jsonb;
    payload text;
begin
    select * into inst from public.institutions where slug = lower(p_slug);
    if inst.id is null or p_form_key not in ('public_apply', 'public_refer')
       or inst.status not in ('trial', 'active', 'past_due', 'grace') then
        return jsonb_build_object('open', false);
    end if;
    prot := private.form_protection(inst.id, p_form_key);
    payload := inst.id::text || ':' || p_form_key || ':' || extract(epoch from now())::bigint || ':' || private.short_token(12);
    return jsonb_build_object(
        'open', true,
        'institution', inst.name,
        'layout', (select l.layout - 'protection' from public.form_layouts l
                   where l.institution_id = inst.id and l.form_key = p_form_key and l.status = 'published'
                   order by l.level_id nulls first limit 1),
        'consent', (select jsonb_build_object('version_id', t.id, 'text_en', t.text_en, 'text_bn', t.text_bn, 'channels', t.channels)
                    from public.consent_texts t where t.institution_id = inst.id and t.form_key = p_form_key
                    order by t.version desc limit 1),
        'captcha', prot ->> 'captcha',
        'form_token', private.form_token_sign(payload));
end
$$;

-- An accepted public form entry becomes a lead (§1.28, §6.3); a known number gets a timeline line.
create or replace function private.form_entry_accepted(p_entry_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    e public.public_form_entries;
    existing uuid;
    v_id uuid;
    course uuid;
begin
    select * into e from public.public_form_entries where id = p_entry_id;
    if e.id is null or e.form_key <> 'public_apply' then
        return null;
    end if;
    select id into existing from public.leads
    where institution_id = e.institution_id and deleted_at is null and merged_into is null
      and (phone = e.phone_norm or alt_phone = e.phone_norm or e.phone_norm = any (extra_phones))
    order by created_at limit 1;
    if existing is not null then
        insert into public.lead_activity (institution_id, lead_id, action, details)
        values (e.institution_id, existing, 'web_form', jsonb_build_object('again', true, 'entry_id', e.id,
            'reviewed_by', e.reviewed_by, 'note', left(e.fields ->> 'note', 500)));
        return existing;
    end if;
    perform set_config('app.lead_system_write', 'on', true);
    v_id := private.lead_insert(e.institution_id, jsonb_strip_nulls(jsonb_build_object(
        'name', left(coalesce(nullif(btrim(e.fields ->> 'name'), ''), 'Web applicant'), 120),
        'phone', e.phone_norm, 'email', nullif(lower(btrim(e.fields ->> 'email')), ''),
        'area', left(e.fields ->> 'area', 120), 'notes', left(e.fields ->> 'note', 5000),
        'source_id', (select id from public.lead_sources where institution_id = e.institution_id and key = 'website'),
        'assignment_method', 'form')));
    course := (select id from public.courses where institution_id = e.institution_id and is_active
               and id::text = e.fields ->> 'course_id');
    if course is not null then
        insert into public.lead_courses (lead_id, course_id, institution_id) values (v_id, course, e.institution_id);
        update public.leads set course_ids = array[course], pipeline_course_id = course where id = v_id;
    end if;
    perform set_config('app.lead_system_write', 'off', true);
    insert into public.lead_activity (institution_id, lead_id, action, details)
    values (e.institution_id, v_id, 'web_form', jsonb_build_object('entry_id', e.id, 'reviewed_by', e.reviewed_by));
    return v_id;
end
$$;

revoke all on function public.public_form_info(text, text) from public;
grant execute on function public.public_form_info(text, text) to anon, authenticated;
revoke all on function private.form_entry_accepted(uuid) from public, anon, authenticated;
