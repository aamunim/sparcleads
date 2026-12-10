-- More tab rows (D227): notification check and push health, What's new list, list design,
-- opted-out list with the matching lead, form inbox count, and the speed check flag.

-- ---------------------------------------------------------------------------
-- Notification check (§1.15 §3.7): my phones and how my last notification went
-- ---------------------------------------------------------------------------

create or replace function public.my_push_status()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'phones', (select count(*) from public.push_tokens t where t.user_id = auth.uid()),
        'devices', coalesce((select jsonb_agg(jsonb_build_object('device_id', d.device_id, 'label', d.device_label,
                'app_version', d.app_version, 'permission', d.permission, 'channel_on', d.channel_on,
                'has_token', d.has_token, 'token_error', d.token_error, 'checked_at', d.checked_at) order by d.checked_at desc)
            from public.push_devices d where d.user_id = auth.uid()), '[]'),
        'last', (select jsonb_build_object('kind', n.kind, 'status', n.push_status, 'at', coalesce(n.delivered_at, n.sent_at, n.created_at),
                    'created_at', n.created_at)
                 from public.notifications n
                 where n.user_id = auth.uid() and n.institution_id = public.current_institution_id()
                   and n.push_status not in ('pending', 'sending')
                 order by n.created_at desc limit 1),
        'last_test', (select jsonb_build_object('status', n.push_status, 'at', n.created_at)
                      from public.notifications n
                      where n.user_id = auth.uid() and n.institution_id = public.current_institution_id() and n.kind = 'test'
                      order by n.created_at desc limit 1),
        'last_error', (select t.last_error from public.push_tokens t where t.user_id = auth.uid() and t.last_error is not null
                       order by t.last_error_at desc nulls last limit 1))
    where public.is_active_member()
$$;

-- ---------------------------------------------------------------------------
-- Push health (§1.15 §3.8): one row per active member; the verdict is worked out in the app
-- ---------------------------------------------------------------------------

create or replace function public.push_health()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not (public.has_permission('settings.manage') or public.has_permission('users.manage')) then
        raise exception 'You don''t have permission to see push health.' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object(
            'user_id', m.user_id, 'name', coalesce(p.full_name, p.email), 'role_key', m.role_key,
            'tokens', (select count(*) from public.push_tokens t where t.user_id = m.user_id),
            'last_ok_at', (select max(t.last_ok_at) from public.push_tokens t where t.user_id = m.user_id),
            'last_error', (select t.last_error from public.push_tokens t where t.user_id = m.user_id and t.last_error is not null
                           order by t.last_error_at desc nulls last limit 1),
            'devices', coalesce((select jsonb_agg(jsonb_build_object('label', d.device_label, 'platform', d.platform,
                    'app_version', d.app_version, 'version_code', d.version_code, 'permission', d.permission,
                    'channel_on', d.channel_on, 'has_token', d.has_token, 'token_error', d.token_error, 'checked_at', d.checked_at)
                    order by d.checked_at desc)
                from public.push_devices d where d.user_id = m.user_id), '[]'),
            'last_push', (select jsonb_build_object('status', n.push_status, 'at', n.created_at)
                          from public.notifications n
                          where n.institution_id = inst and n.user_id = m.user_id and n.push_status not in ('pending', 'sending')
                          order by n.created_at desc limit 1),
            'week', (select jsonb_build_object(
                        'sent', count(*),
                        'ok', count(*) filter (where n.push_status in ('accepted', 'delivered')),
                        'failed', count(*) filter (where n.push_status in ('failed', 'partly')),
                        'no_device', count(*) filter (where n.push_status in ('no_device', 'no_push_service')))
                     from public.notifications n
                     where n.institution_id = inst and n.user_id = m.user_id and n.created_at > now() - interval '7 days'
                       and n.push_status not in ('pending', 'sending')),
            'app_open_at', (select max(s.last_seen_at) from public.user_sessions s where s.user_id = m.user_id and s.revoked_at is null))
            order by coalesce(p.full_name, p.email))
        from public.memberships m
        join public.profiles p on p.id = m.user_id
        where m.institution_id = inst and m.status = 'active'), '[]');
end
$$;

-- ---------------------------------------------------------------------------
-- What's new (§9.1): More → What's new lists every entry this version has
-- ---------------------------------------------------------------------------

create or replace function public.whats_new_list(p_version_code integer)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_agg(to_jsonb(w) || jsonb_build_object('seen',
                exists (select 1 from public.user_help_state s where s.user_id = auth.uid() and s.key = 'whats_new:' || w.key))
            order by w.released_on desc, w.key desc), '[]')
    from (select * from public.whats_new where min_version_code <= p_version_code
          order by released_on desc, key desc limit 50) w
$$;

insert into public.whats_new (key, released_on, min_version_code, title_en, title_bn, items_en, items_bn) values
    ('my-account', '2026-12-11', 1, 'My account', 'আমার অ্যাকাউন্ট',
     array['Change your name, number and password from the app',
           'Two-step sign-in with an authenticator app and backup codes',
           'See the phones you are signed in on and sign them out'],
     array['নাম, নম্বর আর পাসওয়ার্ড অ্যাপ থেকেই বদলান',
           'অথেনটিকেটর অ্যাপ আর ব্যাকআপ কোড দিয়ে দুই ধাপে সাইন-ইন',
           'কোন কোন ফোনে সাইন-ইন করা আছে দেখুন, সাইন আউট করুন']),
    ('more-tools', '2026-12-12', 1, 'Notification check and more', 'নোটিফিকেশন পরীক্ষা আর আরো',
     array['Notification check: find out why a phone gets no notifications',
           'Form inbox and the opted-out list in More',
           'Classic list design: more leads on one screen'],
     array['নোটিফিকেশন পরীক্ষা: ফোনে নোটিফিকেশন কেন আসে না, জানুন',
           'More-এ ফর্ম ইনবক্স আর মেসেজ বন্ধ যাদের তালিকা',
           'ক্লাসিক লিস্ট: এক স্ক্রিনে বেশি লিড'])
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- List design (§1.20): saved on my profile, the same on every phone
-- ---------------------------------------------------------------------------

create or replace function public.set_my_list_design(p_design text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if auth.uid() is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    if p_design not in ('new', 'classic') then
        raise exception 'Choose New or Classic.' using errcode = '22023';
    end if;
    update public.profiles set list_design = p_design, updated_at = now() where id = auth.uid();
end
$$;

create or replace function public.my_profile()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('full_name', p.full_name, 'email', p.email, 'phone', p.phone, 'whatsapp_number', p.whatsapp_number,
        'list_design', p.list_design)
    from public.profiles p where p.id = auth.uid()
$$;

-- ---------------------------------------------------------------------------
-- Opted out (§1.25.7 item 3): each row names the lead with that number, when I may see it
-- ---------------------------------------------------------------------------

create or replace function public.optouts_list(p_channel text default null, p_before timestamptz default null, p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    full_numbers boolean := public.has_permission('consent.manage');
begin
    if not public.has_permission('consent.view') then
        raise exception 'You don''t have permission to see consent.' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object(
            'contact_point_id', x.contact_point_id, 'kind', x.kind, 'channel', x.channel, 'status', x.status,
            'method', x.last_method, 'at', x.updated_at,
            'value', case when full_numbers then x.value_norm
                          else private.mask_target(case x.kind when 'email' then 'email' else 'phone' end, x.value_norm) end,
            'lead_id', l.id, 'lead_name', l.name)
            order by x.updated_at desc)
        from (select c.*, p.kind, p.value_norm from public.contact_consent c join public.contact_points p on p.id = c.contact_point_id
              where c.institution_id = inst and c.status in ('opted_out', 'opted_out_all')
                and (p_channel is null or c.channel = p_channel) and (p_before is null or c.updated_at < p_before)
              order by c.updated_at desc limit least(greatest(p_limit, 1), 50)) x
        left join lateral (
            select le.id, le.name from public.leads le
            where le.institution_id = inst and x.kind <> 'email' and x.value_norm is not null
              and le.phone_hash = private.sha256_hex(x.value_norm) and le.deleted_at is null and le.merged_into is null
              and public.lead_visible(le.institution_id, le.assigned_to, le.created_by, le.course_ids, le.deleted_at,
                                      le.merged_into, le.banked_at)
            order by le.created_at desc limit 1) l on true), '[]');
end
$$;

-- ---------------------------------------------------------------------------
-- Form inbox (§1.28.2): the count pill on More; null when I may not review
-- ---------------------------------------------------------------------------

create or replace function public.form_entries_held_count()
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select case when public.has_permission('forms.review') then
        (select count(*)::integer from public.public_form_entries
         where institution_id = public.current_institution_id() and status = 'held') end
$$;

-- ---------------------------------------------------------------------------
-- Speed check (§1.20 review, mockup #55): only where the platform turns this flag on
-- ---------------------------------------------------------------------------

insert into public.feature_flags (key, description, state, percent, killed)
values ('speed_check', 'More → Speed check: time a few screens and send the result to platform support.', 'off', 0, false)
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.my_push_status(), public.push_health(), public.whats_new_list(integer),
    public.set_my_list_design(text), public.my_profile(), public.optouts_list(text, timestamptz, integer),
    public.form_entries_held_count()
    from public, anon;
grant execute on function public.my_push_status(), public.push_health(), public.whats_new_list(integer),
    public.set_my_list_design(text), public.my_profile(), public.optouts_list(text, timestamptz, integer),
    public.form_entries_held_count()
    to authenticated;
