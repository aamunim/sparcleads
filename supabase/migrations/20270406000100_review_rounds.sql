-- Found in the review rounds of D395: who may see and change what, and the same save sent twice.

-- A role with nothing but "see", "share", "export" and "report" permissions (the Viewer) looks and changes nothing.
create or replace function private.only_looks() returns boolean
language sql stable security definer set search_path = '' as $$
    select public.current_institution_id() is not null and not exists (
        select 1 from public.roles r cross join unnest(r.permissions) p
        where r.institution_id = public.current_institution_id() and r.key = public.current_role_key()
          and p !~ '(\.view(_[a-z]+)?|\.share|\.export|\.report|^reports\..+|^web\.access)$')
$$;
revoke all on function private.only_looks() from public, anon, authenticated;

CREATE OR REPLACE FUNCTION private.handover_get(p_id uuid, p_lock boolean DEFAULT false)
 RETURNS lead_handovers
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    h public.lead_handovers;
begin
    if not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if p_lock then
        select * into h from public.lead_handovers where id = p_id and institution_id = public.current_institution_id() for update;
    else
        select * into h from public.lead_handovers where id = p_id and institution_id = public.current_institution_id();
    end if;
    if h.id is null or not (h.from_user is not distinct from auth.uid() or h.to_user is not distinct from auth.uid() or public.has_permission('leads.edit_all')) then
        raise exception 'It may have been removed, or it is not yours to see.' using errcode = 'P0002';
    end if;
    return h;
end
$function$;

CREATE OR REPLACE FUNCTION public.credit_breakdown(p_user uuid, p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    all_time integer;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if p_user <> auth.uid() and public.current_role_key() <> 'owner' then
        raise exception 'Only the Super Admin sees other people''s breakdown.' using errcode = '42501';
    end if;
    if p_from is null or p_to is null or p_to < p_from then
        raise exception 'Choose the dates again.' using errcode = '22023';
    end if;
    p_from := greatest(p_from, private.credit_start(inst));
    select coalesce(sum((x ->> 't')::numeric), 0)::int into all_time
    from jsonb_array_elements(private.credit_days(inst, private.credit_start(inst), (now() at time zone private.inst_tz(inst))::date)) x
    where x ->> 'u' = p_user::text;
    return (
        with k as (
            select kind, sum(qty) as qty, round(sum(points)) as points from private.credit_points(inst, p_from, p_to, p_user) group by 1
        )
        select jsonb_build_object(
            'user_id', p_user, 'name', (select pr.full_name from public.profiles pr where pr.id = p_user
                and exists (select 1 from public.memberships m where m.institution_id = inst and m.user_id = pr.id)),
            'total', coalesce((select sum(points) from k), 0),
            'kinds', coalesce((select jsonb_agg(jsonb_build_object('kind', k.kind, 'qty', round(k.qty, 2), 'points', k.points,
                'p', r.p) order by k.points desc) from k join private.credit_rules(inst) r using (kind)), '[]'),
            'all_time', all_time,
            'streak', coalesce((select streak from private.credit_streaks(inst) where user_id = p_user), 0),
            'badges', case when coalesce((private.credit_cfg(inst) ->> 'badges')::boolean, true)
                then private.credit_badges(inst, p_user) else '[]'::jsonb end,
            'adjustments', coalesce((select jsonb_agg(jsonb_build_object('points', a.points, 'reason', a.reason, 'day', a.day,
                'by', p.full_name) order by a.created_at desc)
                from public.credit_adjustments a left join public.profiles p on p.id = a.created_by
                where a.institution_id = inst and a.user_id = p_user and a.day between p_from and p_to), '[]'))
            || private.credit_level(inst, all_time)
    );
end
$function$;

CREATE OR REPLACE FUNCTION public.contrib_person(p_user uuid, p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := private.contrib_check(p_from, p_to);
    tz text := private.inst_tz(inst);
begin
    return (
        with r as (
            select r.lead_id, r.name, r.student_ref, r.admitted_at, r.method, (e ->> 'share')::numeric as share,
                (select count(*) from jsonb_array_elements(r.shares)) as people,
                (select count(*) from jsonb_array_elements(r.shares) e2 where (e2 ->> 'share')::numeric > (e ->> 'share')::numeric) + 1 as place
            from private.contrib_rows(inst, p_from, p_to, null) r
            cross join lateral jsonb_array_elements(r.shares) e
            where e ->> 'user_id' = p_user::text
        )
        select jsonb_build_object(
            'user_id', p_user,
            'name', (select pr.full_name from public.profiles pr where pr.id = p_user
                and exists (select 1 from public.memberships m where m.institution_id = inst and m.user_id = pr.id)),
            'worth', coalesce(round((select sum(share) from r), 2), 0),
            'took_part', (select count(*) from r),
            'biggest', (select count(*) from r where place = 1),
            'avg_share', coalesce(round((select avg(share) from r), 4), 0),
            'months', coalesce((select jsonb_agg(jsonb_build_object('month', m, 'worth', round(w, 2)) order by m)
                from (select to_char(admitted_at at time zone tz, 'YYYY-MM') as m, sum(share) as w from r group by 1) g), '[]'),
            'rows', coalesce((select jsonb_agg(jsonb_build_object('lead_id', lead_id, 'name', name, 'student_ref', student_ref,
                'admitted_at', admitted_at, 'share', share, 'place', place, 'people', people) order by admitted_at desc)
                from (select * from r order by admitted_at desc limit 500) x), '[]'))
    );
end
$function$;

CREATE OR REPLACE FUNCTION private.visit_lead(p_lead uuid)
 RETURNS leads
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    if private.only_looks() then
        raise exception 'Your role can only look. Ask an admin (Settings → Roles).' using errcode = '42501';
    end if;
    if not public.is_active_member() or not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into l from public.leads where id = p_lead and institution_id = inst for update;
    if l.id is null or l.deleted_at is not null or l.merged_into is not null
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return l;
end
$function$;

CREATE OR REPLACE FUNCTION public.cancel_follow_up(p_lead_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    if private.only_looks() then
        raise exception 'Your role can only look. Ask an admin (Settings → Roles).' using errcode = '42501';
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.can_write()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    update public.follow_ups set status = 'cancelled', completed_at = now(), completed_by = auth.uid()
    where lead_id = p_lead_id and status = 'pending';
end
$function$;

CREATE OR REPLACE FUNCTION public.schedule_follow_up(p_lead_id uuid, p_due_at timestamp with time zone, p_note text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    kind text;
begin
    if private.only_looks() then
        raise exception 'Your role can only look. Ask an admin (Settings → Roles).' using errcode = '42501';
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst for update;
    if l.id is null or l.deleted_at is not null or not public.can_write()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    select s.kind into kind from public.pipeline_stages s where s.id = l.stage_id;
    if kind in ('won', 'cancelled') then
        raise exception 'This lead is closed. Reopen it first.' using errcode = '55000';
    end if;
    if p_due_at < now() - interval '5 minutes' then
        raise exception 'The next call must be in the future.' using errcode = '22023';
    end if;
    if p_due_at > now() + interval '2 years' then
        raise exception 'Pick a date within 2 years.' using errcode = '22023';
    end if;
    if length(coalesce(p_note, '')) > 500 then
        raise exception 'The note is too long (500 letters at most).' using errcode = '22023';
    end if;
    return private.schedule_follow_up(inst, p_lead_id, p_due_at, p_note, case when kind = 'lost' then 'revive' end, auth.uid());
end
$function$;

CREATE OR REPLACE FUNCTION public.save_phone_call(p_lead_id uuid, p_outcome text, p_notes text, p_duration_sec integer, p_called_at timestamp with time zone, p_direction text, p_device_id text, p_device_call_id text, p_sim_label text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    l public.leads := private.call_lead(p_lead_id);
    v_id uuid;
begin
    if private.only_looks() then
        raise exception 'Your role can only look. Ask an admin (Settings → Roles).' using errcode = '42501';
    end if;
    if coalesce(p_device_id, '') = '' or coalesce(p_device_call_id, '') = '' then
        raise exception 'Could not read this phone. Please try again.' using errcode = '22023';
    end if;
    insert into public.call_logs (institution_id, lead_id, user_id, called_at, outcome, duration_sec, notes, direction, source, channel,
        device_id, device_call_id, sim_label, phone_verified)
    values (l.institution_id, l.id, auth.uid(), p_called_at, p_outcome, p_duration_sec, nullif(btrim(coalesce(p_notes, '')), ''),
        p_direction, 'app', 'phone', p_device_id, p_device_call_id, p_sim_label, true)
    on conflict (user_id, device_id, device_call_id) where device_call_id is not null do nothing
    returning id into v_id;
    if v_id is null then
        perform set_config('app.call_admin', 'on', true);
        update public.call_logs set outcome = p_outcome,
            notes = nullif(concat_ws(E'\n', notes, nullif(btrim(coalesce(p_notes, '')), '')), '')
        where user_id = auth.uid() and device_id = p_device_id and device_call_id = p_device_call_id
        returning id into v_id;
        perform set_config('app.call_admin', 'off', true);
        update public.lead_activity set details = jsonb_set(details, '{outcome}', to_jsonb(p_outcome))
        where lead_id = l.id and action = 'call_logged' and details ->> 'call_id' = v_id::text;
    end if;
    return v_id;
end
$function$;

CREATE OR REPLACE FUNCTION public.log_call(p_lead_id uuid, p_outcome text, p_notes text DEFAULT NULL::text, p_duration_sec integer DEFAULT NULL::integer, p_called_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_direction text DEFAULT 'outgoing'::text, p_channel text DEFAULT 'phone'::text, p_media text DEFAULT NULL::text, p_device_id text DEFAULT NULL::text, p_device_call_id text DEFAULT NULL::text, p_sim_label text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    l public.leads := private.call_lead(p_lead_id);
    v_id uuid;
    v_media text := case when p_channel = 'whatsapp' then coalesce(p_media, 'message') when p_outcome = 'message' then 'message' else p_media end;
begin
    if private.only_looks() then
        raise exception 'Your role can only look. Ask an admin (Settings → Roles).' using errcode = '42501';
    end if;
    -- the same save sent again (the answer was lost, or a later step failed): the call is written once (D395)
    if p_device_call_id is null and p_device_id like 'req:%' then
        perform pg_advisory_xact_lock(hashtextextended('call:' || auth.uid()::text || p_device_id, 0));
        select id into v_id from public.call_logs
        where lead_id = l.id and user_id = auth.uid() and device_id = p_device_id and device_call_id is null;
        if v_id is not null then
            return v_id;
        end if;
    end if;
    if coalesce(p_called_at, now()) > now() + interval '5 minutes' then
        raise exception 'A call cannot be in the future.' using errcode = '22023';
    end if;
    if p_channel = 'whatsapp' and p_outcome = 'switched_off' then
        raise exception 'WhatsApp calls have no "switched off".' using errcode = '22023';
    end if;
    insert into public.call_logs (institution_id, lead_id, user_id, called_at, outcome, duration_sec, notes, direction, source, channel,
        media, device_id, device_call_id, sim_label, phone_verified)
    values (l.institution_id, l.id, auth.uid(), coalesce(p_called_at, now()),
        case when v_media = 'message' then 'message' else p_outcome end, p_duration_sec,
        nullif(btrim(coalesce(p_notes, '')), ''), p_direction, case when p_channel = 'whatsapp' and p_device_call_id like 'wa:%' then 'whatsapp' else 'app' end,
        p_channel, v_media, p_device_id, p_device_call_id, p_sim_label, p_device_call_id is not null)
    returning id into v_id;
    return v_id;
end
$function$;

CREATE OR REPLACE FUNCTION public.can_take_payment()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    select public.fees_on() and public.can_write()
       and coalesce((private.fee_cfg(public.current_institution_id()) -> 'payments' ->> 'enabled')::boolean, true)
       and (private.fee_admin(public.current_institution_id(), auth.uid()) or public.has_permission('payments.manage')
            -- "everybody" is everybody who works on leads; a role that only looks must be named (D395)
            or not (private.only_looks() and coalesce(private.fee_cfg(public.current_institution_id()) -> 'payments' -> 'take' ->> 'mode', 'all') = 'all')
               and private.who_rule_allows(public.current_institution_id(), auth.uid(),
                                       coalesce(private.fee_cfg(public.current_institution_id()) -> 'payments' -> 'take', '{"mode": "all"}')))
$function$;

CREATE OR REPLACE FUNCTION public.record_refund(p_lead_id uuid, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    v_amount numeric := (p ->> 'amount')::numeric;
    v_method text := nullif(btrim(coalesce(p ->> 'method', '')), '');
    v_reason text := nullif(left(btrim(coalesce(p ->> 'reason', '')), 300), '');
    v_txn text := nullif(left(btrim(coalesce(p ->> 'txn_id', '')), 60), '');
    v_paid numeric;
    v_course uuid;
    v_no text;
    v_id uuid;
    v_flow public.approval_flows;
    -- the payment whose money goes back the way it came (D335)
    v_online uuid := nullif(p ->> 'online_payment', '')::uuid;
    v_att public.payment_attempts;
    v_request uuid := nullif(p ->> 'request_id', '')::uuid;
    old public.fee_payments;
begin
    if not public.can_void_payment() and not private.approval_replaying() then
        raise exception 'You can''t give refunds.' using errcode = '42501';
    end if;
    l := private.fee_lead(p_lead_id);
    if v_request is not null then
        -- the same refund sent again gives back the first one, like record_payment (D395)
        perform pg_advisory_xact_lock(hashtextextended('payment:' || inst::text || v_request::text, 0));
        select * into old from public.fee_payments where institution_id = inst and request_id = v_request;
        if old.id is not null then
            if old.lead_id <> l.id or old.kind <> 'refund' then
                raise exception 'Payment not found.' using errcode = 'P0002';
            end if;
            return jsonb_build_object('id', old.id, 'receipt_no', old.receipt_no, 'paid', private.lead_paid(l.id));
        end if;
    end if;
    if private.stage_kind(l.stage_id) = 'won' then
        raise exception 'The student is still admitted. Cancel the admission first, or void a wrong payment.' using errcode = '55000';
    end if;
    perform private.fee_refund_free(l.id);
    v_paid := private.lead_paid(l.id);
    if v_paid <= 0 then
        raise exception 'Nothing left to return.' using errcode = '55000';
    end if;
    if v_amount is null or v_amount <= 0 then
        raise exception 'Please type the amount.' using errcode = '22023';
    end if;
    if v_amount > v_paid then
        raise exception 'That is more than was paid (৳%).', v_paid using errcode = '22023';
    end if;
    if v_online is not null then
        v_att := private.fee_refund_check(inst, l.id, v_online, v_amount);
        v_method := private.gateway_label(jsonb_build_object('provider', v_att.gateway));
    end if;
    if v_method is null then
        raise exception 'Please choose how it was returned.' using errcode = '22023';
    end if;
    if v_reason is null then
        raise exception 'Please write why.' using errcode = '22023';
    end if;
    v_flow := private.approval_flow_for(inst, 'refund', v_amount, null);
    if v_flow.id is not null then
        return private.approval_open(v_flow, 'refund', null, l.id, p, 'Refund ৳' || v_amount || ' · ' || l.name, v_amount, null);
    end if;
    if v_online is not null then
        return private.fee_refund_send(v_att, l.id, v_online, v_amount, v_reason);
    end if;
    select p2.course_id into v_course from public.fee_payments p2
    where p2.lead_id = l.id and p2.kind = 'payment' and p2.voided_at is null order by p2.paid_at desc limit 1;
    v_no := private.next_receipt(inst, 'refund', now());
    insert into public.fee_payments (institution_id, lead_id, course_id, kind, receipt_no, amount, method, txn_id, note, received_by, request_id)
    values (inst, l.id, v_course, 'refund', v_no, v_amount, v_method, v_txn, v_reason, auth.uid(), v_request)
    returning id into v_id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'payment_refunded', jsonb_build_object('payment_id', v_id, 'receipt_no', v_no,
        'amount', v_amount, 'method', v_method, 'reason', v_reason));
    perform private.refresh_lead_fee(l.id);
    return jsonb_build_object('id', v_id, 'receipt_no', v_no, 'paid', v_paid - v_amount);
end
$function$;
