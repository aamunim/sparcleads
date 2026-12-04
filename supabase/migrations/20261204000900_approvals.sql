-- 3-F4: the approval flow builder and the approvals inbox (§3.14 and its review additions).
-- A flow per kind of action (a discount above a share of the fee, a refund, a change of an admitted
-- student's final fee, reopening a closed year): steps of approvers (roles, people, the assignee's
-- manager), any-one or all-of, a timeout that escalates to the admins once and then expires.
-- The action waits as a request and runs when the last step approves. Decisions D152–D154.

insert into public.notification_kinds (key, group_key, switchable, sort, title_en, title_bn) values
    ('approval_requested', 'admission', true, 127, 'Approvals waiting for you', 'আপনার অনুমোদনের অপেক্ষায়'),
    ('approval_decided', 'admission', true, 128, 'Answers to your requests', 'আপনার অনুরোধের উত্তর');

create table public.approval_flows (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    subject_kind text not null check (subject_kind in ('discount', 'refund', 'fee_change', 'year_reopen')),
    -- discount: {min_percent}; refund and fee_change: {min_amount}; year_reopen: {}
    conditions jsonb not null default '{}' check (jsonb_typeof(conditions) = 'object'),
    -- [{mode any|all, approvers: [{type role, key} | {type user, id} | {type manager}]}]
    steps jsonb not null check (jsonb_typeof(steps) = 'array' and jsonb_array_length(steps) between 1 and 5),
    timeout_hours integer not null default 24 check (timeout_hours between 1 and 168),
    active boolean not null default true,
    version integer not null default 1,
    updated_by uuid references auth.users (id) on delete set null,
    updated_at timestamptz not null default now(),
    unique (institution_id, subject_kind)
);

create table public.approval_requests (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    flow_id uuid references public.approval_flows (id) on delete set null,
    flow_version integer not null,
    -- the flow as it was when asked: later edits do not change a waiting request
    steps jsonb not null,
    timeout_hours integer not null,
    subject_kind text not null,
    subject_id uuid,
    lead_id uuid references public.leads (id) on delete cascade,
    -- what runs when approved
    payload jsonb not null default '{}',
    summary text not null check (length(summary) <= 300),
    amount numeric(12, 2),
    percent numeric(6, 2),
    status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'cancelled', 'expired')),
    current_step integer not null default 0,
    step_started_at timestamptz not null default clock_timestamp(),
    escalated boolean not null default false,
    requested_by uuid references auth.users (id) on delete set null default auth.uid(),
    requested_at timestamptz not null default clock_timestamp(),
    decided_by uuid references auth.users (id) on delete set null,
    decided_at timestamptz
);
create index approval_requests_pending_idx on public.approval_requests (institution_id, status, requested_at);
create index approval_requests_subject_idx on public.approval_requests (institution_id, subject_kind, subject_id);
create index approval_requests_lead_idx on public.approval_requests (institution_id, lead_id);

create table public.approval_decisions (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    request_id uuid not null references public.approval_requests (id) on delete cascade,
    step integer not null,
    approver_id uuid references auth.users (id) on delete set null,
    decision text not null check (decision in ('approve', 'reject')),
    comment text check (length(comment) <= 300),
    decided_at timestamptz not null default clock_timestamp(),
    unique (institution_id, request_id, step, approver_id)
);

create or replace function private.is_admin_member(p_institution_id uuid, p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
                   where m.institution_id = p_institution_id and m.user_id = p_user and m.status = 'active' and r.acts_as = 'admin')
$$;

create or replace function private.approver_matches(r public.approval_requests, a jsonb, p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select case a ->> 'type'
        when 'user' then (a ->> 'id')::uuid = p_user
        when 'role' then exists (select 1 from public.memberships m where m.institution_id = r.institution_id
                                 and m.user_id = p_user and m.status = 'active' and m.role_key = a ->> 'key')
        when 'manager' then p_user = (select m.team_lead_id from public.memberships m where m.institution_id = r.institution_id
            and m.user_id = coalesce((select l.assigned_to from public.leads l where l.id = r.lead_id), r.requested_by))
        else false end
$$;

-- May this person decide the request's current step? Never the person who asked.
create or replace function private.approval_eligible(r public.approval_requests, p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select r.status = 'pending' and p_user is not null and p_user is distinct from r.requested_by
       and exists (select 1 from public.memberships m where m.institution_id = r.institution_id and m.user_id = p_user and m.status = 'active')
       and not exists (select 1 from public.approval_decisions d where d.request_id = r.id and d.step = r.current_step and d.approver_id = p_user)
       and (r.escalated and private.is_admin_member(r.institution_id, p_user)
            or exists (select 1 from jsonb_array_elements(r.steps -> r.current_step -> 'approvers') a
                       where private.approver_matches(r, a, p_user)))
$$;

-- Is the current step approved? any: one approval; all: every listed approver, each by a different person.
create or replace function private.approval_step_done(r public.approval_requests)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select case when coalesce(r.steps -> r.current_step ->> 'mode', 'any') = 'any' or r.escalated then
            exists (select 1 from public.approval_decisions d where d.request_id = r.id and d.step = r.current_step and d.decision = 'approve')
        else
            (select count(*) from public.approval_decisions d where d.request_id = r.id and d.step = r.current_step and d.decision = 'approve')
                >= jsonb_array_length(r.steps -> r.current_step -> 'approvers')
            and not exists (select 1 from jsonb_array_elements(r.steps -> r.current_step -> 'approvers') a
                where not exists (select 1 from public.approval_decisions d where d.request_id = r.id and d.step = r.current_step
                                  and d.decision = 'approve' and private.approver_matches(r, a, d.approver_id)))
        end
$$;

-- While an approved action runs, the action's own checks let it through.
create or replace function private.approval_replaying()
returns boolean
language sql
stable
set search_path = ''
as $$
    select coalesce(current_setting('app.approval_replay', true), '') <> ''
$$;

-- The flow an action must go through, if any.
create or replace function private.approval_flow_for(p_institution_id uuid, p_kind text, p_amount numeric, p_percent numeric)
returns public.approval_flows
language sql
stable
security definer
set search_path = ''
as $$
    select f.* from public.approval_flows f
    where f.institution_id = p_institution_id and f.subject_kind = p_kind and f.active and not private.approval_replaying()
      and (f.conditions ->> 'min_percent' is null or coalesce(p_percent, 0) >= (f.conditions ->> 'min_percent')::numeric)
      and (f.conditions ->> 'min_amount' is null or coalesce(abs(p_amount), 0) >= (f.conditions ->> 'min_amount')::numeric)
$$;

create or replace function private.approval_tell_step(r public.approval_requests)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    who uuid;
    by_name text := coalesce((select full_name from public.profiles where id = r.requested_by), '—');
begin
    for who in select m.user_id from public.memberships m where m.institution_id = r.institution_id and m.status = 'active' loop
        continue when not private.approval_eligible(r, who);
        perform private.notify_i18n(r.institution_id, who, 'approval_requested',
            jsonb_build_object('en', jsonb_build_object('title', '✋ Approval needed: ' || r.summary, 'body', 'Asked by ' || by_name),
                               'bn', jsonb_build_object('title', '✋ অনুমোদন দরকার: ' || r.summary, 'body', by_name || ' চেয়েছেন')),
            jsonb_build_object('lead_id', r.lead_id, 'route', '/approvals', 'request_id', r.id),
            'approval:' || r.id || ':' || r.current_step || case when r.escalated then ':e' else '' end, true);
    end loop;
end
$$;

create or replace function private.approval_tell_requester(r public.approval_requests, p_en text, p_bn text, p_comment text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if r.requested_by is not null and r.requested_by is distinct from auth.uid() then
        perform private.notify_i18n(r.institution_id, r.requested_by, 'approval_decided',
            jsonb_build_object('en', jsonb_build_object('title', p_en || r.summary, 'body', p_comment),
                               'bn', jsonb_build_object('title', p_bn || r.summary, 'body', p_comment)),
            jsonb_build_object('lead_id', r.lead_id, 'request_id', r.id), 'approval-answer:' || r.id, false);
    end if;
end
$$;

-- Open a request for an action that needs approval. Returns {status: pending_approval, request_id}.
create or replace function private.approval_open(f public.approval_flows, p_kind text, p_subject uuid, p_lead uuid,
    p_payload jsonb, p_summary text, p_amount numeric, p_percent numeric)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    r public.approval_requests;
begin
    if exists (select 1 from public.approval_requests where institution_id = f.institution_id and subject_kind = p_kind
               and subject_id is not distinct from p_subject and status = 'pending'
               and (p_kind <> 'refund' and p_kind <> 'fee_change' or lead_id = p_lead)) then
        raise exception 'This is already waiting for approval.' using errcode = '55000';
    end if;
    insert into public.approval_requests (institution_id, flow_id, flow_version, steps, timeout_hours, subject_kind, subject_id,
        lead_id, payload, summary, amount, percent)
    values (f.institution_id, f.id, f.version, f.steps, f.timeout_hours, p_kind, p_subject, p_lead, coalesce(p_payload, '{}'),
        left(p_summary, 300), p_amount, p_percent)
    returning * into r;
    if p_lead is not null then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (r.institution_id, p_lead, auth.uid(), 'approval_requested', jsonb_build_object('request_id', r.id, 'kind', p_kind,
            'summary', r.summary));
    end if;
    perform private.approval_tell_step(r);
    return jsonb_build_object('status', 'pending_approval', 'request_id', r.id);
end
$$;

-- What happens to the waiting action when the request closes without approval.
create or replace function private.approval_drop(r public.approval_requests, p_status text, p_note text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if r.subject_kind = 'discount' then
        update public.fee_discounts set status = case when p_status = 'cancelled' then 'cancelled' else 'rejected' end,
            decided_by = auth.uid(), decided_at = now(), decision_note = left(p_note, 500)
        where id = r.subject_id and status = 'pending';
        if r.lead_id is not null then
            perform private.refresh_lead_fee(r.lead_id);
        end if;
    end if;
end
$$;

-- Run the approved action (as the person giving the last approval, with the action's own checks
-- relaxed for this one call).
create or replace function private.approval_apply(r public.approval_requests)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_days int;
begin
    perform set_config('app.approval_replay', r.id::text, true);
    case r.subject_kind
        when 'discount' then
            v_days := coalesce((private.fee_cfg(r.institution_id) ->> 'valid_days')::int, 7);
            update public.fee_discounts set status = 'approved', decided_by = auth.uid(), decided_at = now(),
                expires_at = case when v_days > 0 then now() + make_interval(days => v_days) end
            where id = r.subject_id and status = 'pending';
            if not found then
                raise exception 'The discount was taken back meanwhile.' using errcode = '55000';
            end if;
            insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
            select r.institution_id, d.lead_id, auth.uid(), 'discount_approved', jsonb_build_object('discount_id', d.id,
                'amount', d.amount, 'fee', coalesce(d.fee_name, 'whole fee'), 'approval_request_id', r.id)
            from public.fee_discounts d where d.id = r.subject_id;
            perform private.refresh_lead_fee(r.lead_id);
        when 'refund' then
            perform public.record_refund(r.lead_id, r.payload);
        when 'fee_change' then
            perform public.set_final_fee(r.lead_id, (r.payload ->> 'final')::numeric, r.payload ->> 'reason');
        when 'year_reopen' then
            perform public.academic_year_save(r.subject_id, r.payload);
        else
            raise exception 'Unknown request.' using errcode = '22023';
    end case;
    perform set_config('app.approval_replay', '', true);
end
$$;

create or replace function private.approval_by_name(r public.approval_requests)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((select p.full_name from public.profiles p where p.id = coalesce(r.decided_by,
        (select d.approver_id from public.approval_decisions d where d.request_id = r.id order by d.decided_at desc limit 1))), '—')
$$;

-- ✓ Approve / ✕ Reject (a comment of 3–300 letters is needed to reject).
create or replace function public.approval_decide(p_id uuid, p_approve boolean, p_comment text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    r public.approval_requests;
    v_comment text := nullif(left(btrim(coalesce(p_comment, '')), 300), '');
begin
    if not public.can_write() then
        raise exception 'Your account is read-only.' using errcode = '42501';
    end if;
    select * into r from public.approval_requests where id = p_id and institution_id = inst for update;
    if r.id is null then
        raise exception 'Request not found.' using errcode = 'P0002';
    end if;
    if r.status <> 'pending' then
        raise exception 'Already decided by %.', private.approval_by_name(r) using errcode = '55000';
    end if;
    if r.requested_by = auth.uid() then
        raise exception 'You can''t approve your own request.' using errcode = '42501';
    end if;
    if not private.approval_eligible(r, auth.uid()) then
        raise exception 'You can''t answer this request.' using errcode = '42501';
    end if;
    if not p_approve and length(coalesce(v_comment, '')) < 3 then
        raise exception 'Please write why (at least 3 letters).' using errcode = '22023';
    end if;
    insert into public.approval_decisions (institution_id, request_id, step, approver_id, decision, comment)
    values (inst, r.id, r.current_step, auth.uid(), case when p_approve then 'approve' else 'reject' end, v_comment);
    if not p_approve then
        update public.approval_requests set status = 'rejected', decided_by = auth.uid(), decided_at = now() where id = r.id
        returning * into r;
        perform private.approval_drop(r, 'rejected', v_comment);
        if r.lead_id is not null then
            insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
            values (inst, r.lead_id, auth.uid(), 'approval_rejected', jsonb_build_object('request_id', r.id, 'kind', r.subject_kind,
                'summary', r.summary, 'comment', v_comment));
        end if;
        perform private.approval_tell_requester(r, '✕ Not approved: ', '✕ অনুমোদন হয়নি: ', v_comment);
        return jsonb_build_object('status', 'rejected');
    end if;
    if not private.approval_step_done(r) then
        return jsonb_build_object('status', 'pending', 'step', r.current_step);
    end if;
    if r.current_step + 1 < jsonb_array_length(r.steps) then
        update public.approval_requests set current_step = current_step + 1, step_started_at = clock_timestamp(), escalated = false
        where id = r.id returning * into r;
        perform private.approval_tell_step(r);
        return jsonb_build_object('status', 'pending', 'step', r.current_step);
    end if;
    update public.approval_requests set status = 'approved', decided_by = auth.uid(), decided_at = now() where id = r.id
    returning * into r;
    perform private.approval_apply(r);
    if r.lead_id is not null then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, r.lead_id, auth.uid(), 'approval_approved', jsonb_build_object('request_id', r.id, 'kind', r.subject_kind,
            'summary', r.summary, 'comment', v_comment));
    end if;
    perform private.approval_tell_requester(r, '✅ Approved: ', '✅ অনুমোদিত: ', v_comment);
    return jsonb_build_object('status', 'approved');
end
$$;

-- The person who asked (or an admin) takes the request back.
create or replace function public.approval_cancel(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    r public.approval_requests;
begin
    select * into r from public.approval_requests where id = p_id and institution_id = inst for update;
    if r.id is null then
        raise exception 'Request not found.' using errcode = 'P0002';
    end if;
    if r.status <> 'pending' then
        raise exception 'Already decided by %.', private.approval_by_name(r) using errcode = '55000';
    end if;
    if r.requested_by is distinct from auth.uid() and not private.is_admin_member(inst, auth.uid()) then
        raise exception 'Only the person who asked can take it back.' using errcode = '42501';
    end if;
    update public.approval_requests set status = 'cancelled', decided_by = auth.uid(), decided_at = now() where id = r.id
    returning * into r;
    perform private.approval_drop(r, 'cancelled', null);
end
$$;

create or replace function private.approval_row(r public.approval_requests)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', r.id, 'kind', r.subject_kind, 'summary', r.summary, 'lead_id', r.lead_id, 'lead', l.name,
        'amount', r.amount, 'percent', r.percent, 'status', r.status, 'step', r.current_step, 'steps', jsonb_array_length(r.steps),
        'mode', coalesce(r.steps -> r.current_step ->> 'mode', 'any'), 'escalated', r.escalated,
        'requested_by', p.full_name, 'requested_at', r.requested_at, 'step_started_at', r.step_started_at,
        'due_at', r.step_started_at + make_interval(hours => r.timeout_hours), 'decided_at', r.decided_at,
        'mine', r.requested_by = auth.uid(), 'can_decide', private.approval_eligible(r, auth.uid()) and public.can_write(),
        'decisions', coalesce((select jsonb_agg(jsonb_build_object('step', d.step, 'by', dp.full_name, 'decision', d.decision,
                'comment', d.comment, 'at', d.decided_at) order by d.decided_at)
            from public.approval_decisions d left join public.profiles dp on dp.id = d.approver_id where d.request_id = r.id), '[]'))
    from (select 1) x
    left join public.leads l on l.id = r.lead_id
    left join public.profiles p on p.id = r.requested_by
$$;

-- More → Approvals. p_filter: to_answer (default), mine, all (admins: everything waiting), done (answered lately).
create or replace function public.approvals_inbox(p_filter text default 'to_answer')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    me uuid := auth.uid();
    admin boolean := private.is_admin_member(inst, me);
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return jsonb_build_object('is_admin', admin, 'rows', coalesce((select jsonb_agg(private.approval_row(r) order by r.requested_at)
        from public.approval_requests r
        where r.institution_id = inst and case coalesce(p_filter, 'to_answer')
            when 'mine' then r.requested_by = me and (r.status = 'pending' or r.decided_at > now() - interval '30 days')
            when 'all' then admin and r.status = 'pending'
            when 'done' then r.status <> 'pending' and r.decided_at > now() - interval '30 days'
                and (admin or exists (select 1 from public.approval_decisions d where d.request_id = r.id and d.approver_id = me))
            else private.approval_eligible(r, me) end), '[]'));
end
$$;

-- The badge on More → Approvals.
create or replace function public.approvals_to_answer()
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select count(*)::int from public.approval_requests r
    where r.institution_id = public.current_institution_id() and r.status = 'pending' and private.approval_eligible(r, auth.uid())
$$;

-- The lead's own waiting requests (the lead page shows "Waiting for approval").
create or replace function public.lead_approvals(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return coalesce((select jsonb_agg(private.approval_row(r) order by r.requested_at)
        from public.approval_requests r where r.lead_id = l.id and r.status = 'pending'), '[]');
end
$$;

-- ---------------------------------------------------------------------------
-- Settings → Approval flows
-- ---------------------------------------------------------------------------

create or replace function public.approval_flows_list()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return jsonb_build_object('can_edit', public.has_permission('settings.manage') and public.can_write(),
        'flows', coalesce((select jsonb_agg(jsonb_build_object('kind', k.kind, 'id', f.id, 'conditions', coalesce(f.conditions, '{}'),
                'steps', coalesce(f.steps, '[]'), 'timeout_hours', coalesce(f.timeout_hours, 24), 'active', coalesce(f.active, false),
                'version', f.version, 'waiting', (select count(*) from public.approval_requests r
                    where r.institution_id = inst and r.subject_kind = k.kind and r.status = 'pending')) order by k.o)
            from (values ('discount', 1), ('refund', 2), ('fee_change', 3), ('year_reopen', 4)) k(kind, o)
            left join public.approval_flows f on f.institution_id = inst and f.subject_kind = k.kind), '[]'),
        'roles', coalesce((select jsonb_agg(jsonb_build_object('key', r.key, 'name_en', r.name_en, 'name_bn', r.name_bn) order by r.rank desc)
            from public.roles r where r.institution_id = inst and r.key <> 'owner'), '[]'));
end
$$;

-- Save the flow of one kind: {conditions, steps, timeout_hours, active}.
create or replace function public.approval_flow_save(p_kind text, p jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_steps jsonb := coalesce(p -> 'steps', '[]');
    v_cond jsonb := coalesce(p -> 'conditions', '{}');
    s jsonb;
    a jsonb;
begin
    if not (public.has_permission('settings.manage') and public.can_write()) then
        raise exception 'Only an admin can change approval flows.' using errcode = '42501';
    end if;
    if p_kind not in ('discount', 'refund', 'fee_change', 'year_reopen') then
        raise exception 'Unknown kind.' using errcode = '22023';
    end if;
    if jsonb_typeof(v_steps) <> 'array' or jsonb_array_length(v_steps) not between 1 and 5 then
        raise exception 'A flow has 1 to 5 steps.' using errcode = '22023';
    end if;
    for s in select value from jsonb_array_elements(v_steps) loop
        if coalesce(s ->> 'mode', 'any') not in ('any', 'all') or jsonb_typeof(s -> 'approvers') <> 'array'
           or jsonb_array_length(s -> 'approvers') not between 1 and 10 then
            raise exception 'Each step needs 1 to 10 approvers.' using errcode = '22023';
        end if;
        for a in select value from jsonb_array_elements(s -> 'approvers') loop
            if not (a ->> 'type' = 'manager'
                    or a ->> 'type' = 'role' and exists (select 1 from public.roles r where r.institution_id = inst and r.key = a ->> 'key')
                    or a ->> 'type' = 'user' and exists (select 1 from public.memberships m where m.institution_id = inst
                                                         and m.user_id = (a ->> 'id')::uuid and m.status = 'active')) then
                raise exception 'Unknown approver.' using errcode = '22023';
            end if;
        end loop;
    end loop;
    if (v_cond ->> 'min_percent') is not null and (v_cond ->> 'min_percent')::numeric not between 0 and 100
       or (v_cond ->> 'min_amount') is not null and (v_cond ->> 'min_amount')::numeric < 0 then
        raise exception 'Check the condition.' using errcode = '22023';
    end if;
    insert into public.approval_flows (institution_id, subject_kind, conditions, steps, timeout_hours, active, updated_by)
    values (inst, p_kind, v_cond, v_steps, coalesce((p ->> 'timeout_hours')::int, 24), coalesce((p ->> 'active')::boolean, true), auth.uid())
    on conflict (institution_id, subject_kind) do update set conditions = excluded.conditions, steps = excluded.steps,
        timeout_hours = excluded.timeout_hours, active = excluded.active, updated_by = excluded.updated_by,
        updated_at = now(), version = public.approval_flows.version + 1;
end
$$;

-- ---------------------------------------------------------------------------
-- Every 15 minutes: a step past its time escalates to the admins once, then the request expires.
-- ---------------------------------------------------------------------------

create or replace function private.approvals_tick()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    r public.approval_requests;
begin
    for r in select * from public.approval_requests where status = 'pending'
             and step_started_at + make_interval(hours => timeout_hours) <= now() for update skip locked loop
        if not r.escalated then
            update public.approval_requests set escalated = true, step_started_at = clock_timestamp() where id = r.id returning * into r;
            if r.lead_id is not null then
                insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
                values (r.institution_id, r.lead_id, null, 'approval_escalated', jsonb_build_object('request_id', r.id,
                    'kind', r.subject_kind, 'summary', r.summary, 'step', r.current_step));
            end if;
            perform private.approval_tell_step(r);
        else
            update public.approval_requests set status = 'expired', decided_at = now() where id = r.id returning * into r;
            perform private.approval_drop(r, 'expired', 'No answer in time');
            if r.lead_id is not null then
                insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
                values (r.institution_id, r.lead_id, null, 'approval_expired', jsonb_build_object('request_id', r.id,
                    'kind', r.subject_kind, 'summary', r.summary));
            end if;
            perform private.approval_tell_requester(r, '⌛ No answer in time: ', '⌛ সময়মতো উত্তর আসেনি: ', null);
        end if;
    end loop;
end
$$;

do $$
begin
    if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
        create extension if not exists pg_cron;
        perform cron.schedule('approvals', '*/15 * * * *', 'select private.approvals_tick()');
    end if;
end
$$;

alter table public.approval_flows enable row level security;
alter table public.approval_requests enable row level security;
alter table public.approval_decisions enable row level security;
create policy approval_flows_select on public.approval_flows for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
-- requesters, people who decided and admins (approvers read their inbox through approvals_inbox)
create policy approval_requests_select on public.approval_requests for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and (requested_by = (select auth.uid()) or (select public.has_permission('settings.manage'))
                or exists (select 1 from public.approval_decisions d where d.request_id = id and d.approver_id = (select auth.uid()))));
create policy approval_decisions_select on public.approval_decisions for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and (approver_id = (select auth.uid()) or (select public.has_permission('settings.manage'))));
revoke all on public.approval_flows, public.approval_requests, public.approval_decisions from anon, authenticated;
grant select on public.approval_flows, public.approval_requests, public.approval_decisions to authenticated;

-- ---------------------------------------------------------------------------
-- The actions that wait for approval (their earlier versions, with the approval gate)
-- ---------------------------------------------------------------------------

create or replace function public.request_discount(p_neg_id uuid, p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    n public.lead_negotiations := private.open_neg(p_neg_id);
    inst uuid := n.institution_id;
    l public.leads;
    cfg jsonb := private.fee_cfg(inst);
    c public.courses;
    f public.course_fees;
    v_kind text := coalesce(p ->> 'kind', 'amount');
    v_value numeric := (p ->> 'value')::numeric;
    v_reason text := nullif(left(btrim(coalesce(p ->> 'reason', '')), 60), '');
    v_note text := nullif(left(btrim(coalesce(p ->> 'note', '')), 500), '');
    num jsonb := private.neg_numbers(n.id);
    v_full numeric := (num ->> 'full')::numeric;
    v_base numeric;
    v_amount numeric;
    v_active numeric;
    v_after numeric;
    v_limit numeric := private.discount_limit(inst, auth.uid());
    v_status text;
    v_days int := coalesce((cfg ->> 'valid_days')::int, 7);
    v_id uuid;
    by_name text := coalesce((select full_name from public.profiles where id = auth.uid()), '—');
    who uuid;
    v_flow public.approval_flows;
    v_req jsonb;
begin
    select * into l from public.leads where id = n.lead_id;
    select * into c from public.courses where id = n.course_id;
    if v_kind not in ('amount', 'percent') then
        raise exception 'Unknown kind.' using errcode = '22023';
    end if;
    if v_value is null or v_value <= 0 then
        raise exception 'Please type the discount.' using errcode = '22023';
    end if;
    if v_kind = 'percent' and v_value > 100 then
        raise exception 'A discount cannot be more than 100%%.' using errcode = '22023';
    end if;
    if v_reason is null and coalesce((cfg ->> 'reason_required')::boolean, true) then
        raise exception 'Please choose a reason.' using errcode = '22023';
    end if;
    if p ->> 'fee_id' is not null then
        select * into f from public.course_fees where id = (p ->> 'fee_id')::uuid and course_id = n.course_id and is_active;
        if f.id is null then
            raise exception 'This fee is not on the course''s list.' using errcode = '22023';
        end if;
        v_base := f.amount;
    else
        v_base := v_full;
    end if;
    v_amount := round(case when v_kind = 'percent' then v_base * v_value / 100 else v_value end, 0);
    if v_amount <= 0 then
        raise exception 'Please type the discount.' using errcode = '22023';
    end if;
    if v_amount > v_base then
        raise exception 'The discount is more than the fee (৳%).', v_base using errcode = '22023';
    end if;
    select coalesce(sum(d.amount), 0) into v_active from public.fee_discounts d
    where d.negotiation_id = n.id and (private.discount_active(d) or d.status = 'pending');
    if v_active + v_amount > v_full then
        raise exception 'All discounts together would be more than the full fee (৳%).', v_full using errcode = '22023';
    end if;
    v_after := case when v_full > 0 then round((v_active + v_amount) * 100 / v_full, 2) else 100 end;
    v_status := case when v_limit >= v_after then 'approved' else 'pending' end;
    -- an approval flow for discounts this big decides instead of the approval limits (§3.14)
    v_flow := private.approval_flow_for(inst, 'discount', v_amount, v_after);
    if v_flow.id is not null then
        v_status := 'pending';
    end if;
    insert into public.fee_discounts (institution_id, negotiation_id, lead_id, course_id, fee_id, fee_name, kind, value, amount,
        percent_after, reason, note, status, requested_by, decided_by, decided_at, expires_at)
    values (inst, n.id, n.lead_id, n.course_id, f.id, f.name, v_kind, v_value, v_amount, v_after, v_reason, v_note, v_status,
        auth.uid(), case when v_status = 'approved' then auth.uid() end, case when v_status = 'approved' then now() end,
        case when v_status = 'approved' and v_days > 0 then now() + make_interval(days => v_days) end)
    returning id into v_id;
    update public.lead_negotiations set updated_at = now() where id = n.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, n.lead_id, auth.uid(), case when v_status = 'approved' then 'discount_approved' else 'discount_requested' end,
        jsonb_build_object('discount_id', v_id, 'amount', v_amount, 'fee', coalesce(f.name, 'whole fee'), 'course', c.name,
                           'percent_after', v_after, 'reason', v_reason, 'note', v_note));
    perform private.refresh_lead_fee(n.lead_id);
    if v_flow.id is not null then
        v_req := private.approval_open(v_flow, 'discount', v_id, n.lead_id,
            jsonb_build_object('amount', v_amount, 'percent_after', v_after, 'course', c.name),
            'Discount ৳' || v_amount || ' (' || v_after || '%) · ' || l.name || ' · ' || c.name, v_amount, v_after);
    elsif v_status = 'pending' then
        -- "💰 Discount request" to the owner's Team Lead and everyone whose limit covers it
        for who in
            select distinct m.user_id from public.memberships m
            where m.institution_id = inst and m.status = 'active' and m.user_id <> auth.uid()
              and (m.user_id = (select t.team_lead_id from public.memberships t
                                where t.institution_id = inst and t.user_id = l.assigned_to)
                   or private.discount_limit(inst, m.user_id) >= v_after
                      and (private.fee_admin(inst, m.user_id)
                           or exists (select 1 from private.member_role(inst, m.user_id) r
                                      where 'discounts.approve' = any (r.permissions) or 'discounts.approve_limited' = any (r.permissions))))
        loop
            perform private.notify_i18n(inst, who, 'discount',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '💰 Discount request: ' || l.name,
                        'body', '৳' || v_amount || ' off ' || coalesce(f.name, 'the whole fee') || ' · ' || c.name
                                || coalesce(' · ' || v_reason, '') || ' · by ' || by_name),
                    'bn', jsonb_build_object('title', '💰 ছাড়ের অনুরোধ: ' || l.name,
                        'body', '৳' || v_amount || ' ছাড় · ' || coalesce(f.name, 'পুরো ফি') || ' · ' || c.name
                                || coalesce(' · ' || v_reason, '') || ' · ' || by_name)),
                jsonb_build_object('lead_id', l.id, 'route', '/discounts', 'discount_id', v_id), 'discount:' || v_id, false);
        end loop;
    end if;
    return jsonb_build_object('id', v_id, 'status', v_status, 'amount', v_amount, 'percent_after', v_after, 'limit', v_limit,
        'approval_request_id', v_req ->> 'request_id');
end
$$;


create or replace function public.decide_discount(p_id uuid, p_approve boolean, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    d public.fee_discounts;
    n public.lead_negotiations;
    l public.leads;
    v_limit numeric := private.discount_limit(inst, auth.uid());
    v_days int := coalesce((private.fee_cfg(inst) ->> 'valid_days')::int, 7);
    v_note text := nullif(left(btrim(coalesce(p_note, '')), 500), '');
    by_name text := coalesce((select full_name from public.profiles where id = auth.uid()), '—');
begin
    select * into d from public.fee_discounts where id = p_id and institution_id = inst;
    if d.id is null then
        raise exception 'Discount not found.' using errcode = 'P0002';
    end if;
    n := private.open_neg(d.negotiation_id);
    select * into d from public.fee_discounts where id = p_id for update;
    if d.status <> 'pending' then
        raise exception 'This request was already answered.' using errcode = '55000';
    end if;
    if exists (select 1 from public.approval_requests r where r.subject_kind = 'discount' and r.subject_id = d.id and r.status = 'pending') then
        raise exception 'This discount follows an approval flow. Answer it in Approvals.' using errcode = '55000';
    end if;
    if p_approve and v_limit < d.percent_after then
        raise exception 'You may approve discounts up to %%% of the course fee.', v_limit using errcode = '42501';
    end if;
    if not p_approve and v_limit <= 0 then
        raise exception 'You can''t answer discount requests.' using errcode = '42501';
    end if;
    update public.fee_discounts set status = case when p_approve then 'approved' else 'rejected' end,
        decided_by = auth.uid(), decided_at = now(), decision_note = v_note,
        expires_at = case when p_approve and v_days > 0 then now() + make_interval(days => v_days) end
    where id = d.id;
    update public.lead_negotiations set updated_at = now() where id = n.id;
    select * into l from public.leads where id = d.lead_id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, d.lead_id, auth.uid(), case when p_approve then 'discount_approved' else 'discount_rejected' end,
        jsonb_build_object('discount_id', d.id, 'amount', d.amount, 'fee', coalesce(d.fee_name, 'whole fee'), 'note', v_note));
    perform private.refresh_lead_fee(d.lead_id);
    if d.requested_by is not null and d.requested_by <> auth.uid() then
        perform private.notify_i18n(inst, d.requested_by, 'discount',
            jsonb_build_object(
                'en', jsonb_build_object('title', case when p_approve then '✅ Discount approved: ' else '✕ Discount not approved: ' end || l.name,
                    'body', '৳' || d.amount || ' · by ' || by_name || coalesce(' · ' || v_note, '')),
                'bn', jsonb_build_object('title', case when p_approve then '✅ ছাড় অনুমোদিত: ' else '✕ ছাড় অনুমোদন হয়নি: ' end || l.name,
                    'body', '৳' || d.amount || ' · ' || by_name || coalesce(' · ' || v_note, ''))),
            jsonb_build_object('lead_id', l.id), 'discount-answer:' || d.id, false);
    end if;
end
$$;


create or replace function public.cancel_discount(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    d public.fee_discounts;
    n public.lead_negotiations;
begin
    select * into d from public.fee_discounts where id = p_id and institution_id = inst;
    if d.id is null then
        raise exception 'Discount not found.' using errcode = 'P0002';
    end if;
    n := private.open_neg(d.negotiation_id);
    select * into d from public.fee_discounts where id = p_id for update;
    if d.status not in ('pending', 'approved') then
        raise exception 'This discount is already closed.' using errcode = '55000';
    end if;
    if d.requested_by is distinct from auth.uid() and private.discount_limit(inst, auth.uid()) < d.percent_after then
        raise exception 'Only the person who asked, or someone who may approve it, can take it back.' using errcode = '42501';
    end if;
    update public.fee_discounts set status = 'cancelled', decided_by = auth.uid(), decided_at = now() where id = d.id;
    update public.approval_requests set status = 'cancelled', decided_by = auth.uid(), decided_at = now()
    where subject_kind = 'discount' and subject_id = d.id and status = 'pending';
    update public.lead_negotiations set updated_at = now() where id = n.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, d.lead_id, auth.uid(), 'discount_cancelled',
        jsonb_build_object('discount_id', d.id, 'amount', d.amount, 'fee', coalesce(d.fee_name, 'whole fee')));
    perform private.refresh_lead_fee(d.lead_id);
end
$$;


create or replace function public.discount_queue()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_limit numeric := private.discount_limit(inst, auth.uid());
begin
    if not public.can_use_fees() then
        raise exception 'Fee negotiation is turned off for you. Ask an admin.' using errcode = '42501';
    end if;
    return jsonb_build_object('limit', v_limit, 'rows', coalesce((
        select jsonb_agg(jsonb_build_object('id', d.id, 'lead_id', l.id, 'lead', l.name, 'fee_name', d.fee_name,
                'amount', d.amount, 'kind', d.kind, 'value', d.value, 'percent_after', d.percent_after,
                'course', c.name, 'course_bn', c.name_bn, 'full', (private.neg_numbers(d.negotiation_id) ->> 'full')::numeric,
                'reason', d.reason, 'note', d.note, 'by', p.full_name, 'at', d.requested_at, 'mine', d.requested_by = auth.uid(),
                'can_approve', v_limit >= d.percent_after and public.can_write(),
                'can_reject', v_limit > 0 and public.can_write())
            order by d.requested_at)
        from public.fee_discounts d
        join public.leads l on l.id = d.lead_id
        join public.courses c on c.id = d.course_id
        left join public.profiles p on p.id = d.requested_by
        where d.institution_id = inst and d.status = 'pending'
          and not exists (select 1 from public.approval_requests ar where ar.subject_kind = 'discount' and ar.subject_id = d.id and ar.status = 'pending') and l.deleted_at is null and l.merged_into is null
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)), '[]'));
end
$$;


create or replace function public.discounts_to_answer()
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select case when not public.can_use_fees() then 0 else (
        select count(*)::int from public.fee_discounts d join public.leads l on l.id = d.lead_id
        where d.institution_id = public.current_institution_id() and d.status = 'pending'
          and not exists (select 1 from public.approval_requests ar where ar.subject_kind = 'discount' and ar.subject_id = d.id and ar.status = 'pending')
          and d.requested_by is distinct from auth.uid()
          and private.discount_limit(d.institution_id, auth.uid()) >= d.percent_after
          and l.deleted_at is null and l.merged_into is null
          and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at))
    end
$$;


create or replace function public.record_refund(p_lead_id uuid, p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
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
begin
    if not public.can_void_payment() and not private.approval_replaying() then
        raise exception 'You can''t give refunds.' using errcode = '42501';
    end if;
    l := private.fee_lead(p_lead_id);
    if private.stage_kind(l.stage_id) = 'won' then
        raise exception 'The student is still admitted. Cancel the admission first, or void a wrong payment.' using errcode = '55000';
    end if;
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
    select p2.course_id into v_course from public.fee_payments p2
    where p2.lead_id = l.id and p2.kind = 'payment' and p2.voided_at is null order by p2.paid_at desc limit 1;
    v_no := private.next_receipt(inst, 'refund', now());
    insert into public.fee_payments (institution_id, lead_id, course_id, kind, receipt_no, amount, method, txn_id, note, received_by)
    values (inst, l.id, v_course, 'refund', v_no, v_amount, v_method, v_txn, v_reason, auth.uid())
    returning id into v_id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'payment_refunded', jsonb_build_object('payment_id', v_id, 'receipt_no', v_no,
        'amount', v_amount, 'method', v_method, 'reason', v_reason));
    perform private.refresh_lead_fee(l.id);
    return jsonb_build_object('id', v_id, 'receipt_no', v_no, 'paid', v_paid - v_amount);
end
$$;


create or replace function public.set_final_fee(p_lead_id uuid, p_final numeric, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    n public.lead_negotiations;
    v_reason text := nullif(left(btrim(coalesce(p_reason, '')), 300), '');
    v_paid numeric;
    v_flow public.approval_flows;
begin
    if not public.module_on('fees') or not private.can_change_final(inst) and not private.approval_replaying() then
        raise exception 'You can''t change the fee.' using errcode = '42501';
    end if;
    l := private.fee_lead(p_lead_id);
    select * into n from public.lead_negotiations where lead_id = l.id and status = 'locked' for update;
    if l.admitted_at is null or n.id is null then
        raise exception 'Only an admitted student''s fee can be changed.' using errcode = '55000';
    end if;
    if v_reason is null then
        raise exception 'Please write why.' using errcode = '22023';
    end if;
    if p_final is null or p_final < 0 or p_final > n.list_total then
        raise exception 'The final fee must be between ৳0 and ৳%.', n.list_total using errcode = '22023';
    end if;
    v_paid := private.lead_paid(l.id, n.course_id);
    if p_final < v_paid then
        raise exception 'More than that is already paid (৳%). Refund first.', v_paid using errcode = '55000';
    end if;
    v_flow := private.approval_flow_for(inst, 'fee_change', n.final_total - p_final, null);
    if v_flow.id is not null then
        return private.approval_open(v_flow, 'fee_change', n.id, l.id, jsonb_build_object('final', p_final, 'reason', v_reason),
            'Final fee ৳' || n.final_total || ' → ৳' || p_final || ' · ' || l.name, n.final_total - p_final, null);
    end if;
    update public.lead_negotiations set final_total = p_final where id = n.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'final_fee_changed', jsonb_build_object('from', n.final_total, 'to', p_final,
        'discount_from', n.list_total - n.final_total, 'discount_to', n.list_total - p_final, 'reason', v_reason));
    perform private.refresh_lead_fee(l.id);
    return jsonb_build_object('final', p_final, 'paid', v_paid, 'due', p_final - v_paid);
end
$$;


create or replace function public.academic_year_save(p_id uuid, p_row jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_name text := btrim(coalesce(p_row ->> 'name', ''));
    v_start date;
    v_end date;
    v_opens date;
    v_closes date;
    v_status text := coalesce(p_row ->> 'status', 'open');
    old public.academic_years;
    v_id uuid;
    v_flow public.approval_flows;
begin
    if inst is null or not public.can_write() or not public.has_permission('year.manage') and not private.approval_replaying() then
        raise exception 'Only an admin can change academic years.' using errcode = '42501';
    end if;
    if v_name = '' or length(v_name) > 40 then
        raise exception 'Please enter a name, e.g. 2026–27.' using errcode = '22023';
    end if;
    begin
        v_start := (p_row ->> 'start_date')::date;
        v_end := (p_row ->> 'end_date')::date;
        v_opens := (p_row ->> 'admission_opens')::date;
        v_closes := (p_row ->> 'admission_closes')::date;
    exception when others then
        raise exception 'Dates must look like 2026-07-01.' using errcode = '22023';
    end;
    if v_start is null or v_end is null then
        raise exception 'Please choose the start and end dates.' using errcode = '22023';
    end if;
    if v_end <= v_start then
        raise exception 'The end date must be after the start date.' using errcode = '22023';
    end if;
    if v_end > v_start + 800 then
        raise exception 'A year can be at most two years long.' using errcode = '22023';
    end if;
    if v_opens is not null and v_closes is not null and v_closes < v_opens then
        raise exception 'Admission must close after it opens.' using errcode = '22023';
    end if;
    if v_status not in ('planning', 'open', 'closed', 'archived') then
        raise exception 'Unknown status.' using errcode = '22023';
    end if;
    if p_id is not null then
        select * into old from public.academic_years where id = p_id and institution_id = inst for update;
        if old.id is null then
            raise exception 'Year not found.' using errcode = 'P0002';
        end if;
    end if;
    if v_status in ('closed', 'archived') and coalesce(old.status, 'open') not in ('closed', 'archived')
       and not public.has_permission('year.close') then
        raise exception 'You can''t close an admission year.' using errcode = '42501';
    end if;
    if old.status in ('closed', 'archived') and v_status in ('planning', 'open') then
        v_flow := private.approval_flow_for(inst, 'year_reopen', null, null);
        if v_flow.id is not null then
            -- the year stays closed until the flow approves; the request runs this save again
            perform private.approval_open(v_flow, 'year_reopen', old.id, null, p_row, 'Reopen the year ' || old.name, null, null);
            return old.id;
        end if;
    end if;
    if old.status in ('closed', 'archived') and v_status in ('planning', 'open') and not public.has_permission('year.reopen')
       and not private.approval_replaying() then
        raise exception 'Only someone who may reopen years can open a closed year.' using errcode = '42501';
    end if;
    begin
        if old.id is null then
            insert into public.academic_years (institution_id, name, start_date, end_date, admission_opens, admission_closes, status)
            values (inst, v_name, v_start, v_end, v_opens, v_closes, v_status)
            returning id into v_id;
        else
            update public.academic_years set name = v_name, start_date = v_start, end_date = v_end, admission_opens = v_opens,
                admission_closes = v_closes, status = v_status, updated_at = now()
            where id = old.id
            returning id into v_id;
        end if;
    exception when unique_violation then
        raise exception 'A year with this name already exists.' using errcode = '23505';
    end;
    perform private.audit(inst, 'academic_year.saved', 'academic_year', v_id::text,
        case when old.id is null then null else to_jsonb(old) end,
        (select to_jsonb(y) from public.academic_years y where y.id = v_id));
    return v_id;
end
$$;


revoke all on function private.is_admin_member(uuid, uuid), private.approver_matches(public.approval_requests, jsonb, uuid),
    private.approval_eligible(public.approval_requests, uuid), private.approval_step_done(public.approval_requests),
    private.approval_replaying(), private.approval_flow_for(uuid, text, numeric, numeric),
    private.approval_tell_step(public.approval_requests), private.approval_tell_requester(public.approval_requests, text, text, text),
    private.approval_open(public.approval_flows, text, uuid, uuid, jsonb, text, numeric, numeric),
    private.approval_drop(public.approval_requests, text, text), private.approval_apply(public.approval_requests),
    private.approval_by_name(public.approval_requests), private.approval_row(public.approval_requests), private.approvals_tick()
    from public, anon, authenticated;
revoke all on function public.approval_decide(uuid, boolean, text), public.approval_cancel(uuid), public.approvals_inbox(text),
    public.approvals_to_answer(), public.lead_approvals(uuid), public.approval_flows_list(), public.approval_flow_save(text, jsonb)
    from public, anon;
grant execute on function public.approval_decide(uuid, boolean, text), public.approval_cancel(uuid), public.approvals_inbox(text),
    public.approvals_to_answer(), public.lead_approvals(uuid), public.approval_flows_list(), public.approval_flow_save(text, jsonb)
    to authenticated;
