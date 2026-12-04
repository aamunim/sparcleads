-- Rollback for 20261204000100_admission.sql
drop function if exists public.cancel_admission(uuid, text, text),
    public.mark_admitted(uuid, uuid, uuid, timestamptz, text, text, uuid), public.admission_form(uuid),
    public.admission_batches(uuid), private.batch_taken(uuid), public.student_id_rule_save(text, uuid, jsonb),
    public.preview_student_ref(uuid, uuid, uuid), private.next_student_ref(uuid, uuid, uuid, uuid, timestamptz, boolean),
    private.ref_used(uuid, text, uuid), private.student_rule(uuid, uuid, uuid), private.ref_year(uuid, uuid, timestamptz),
    private.ref_format(text, integer, text, bigint), public.can_cancel_admission(), public.can_mark_admitted(),
    private.who_rule_allows(uuid, uuid, jsonb), public.batch_section_save(uuid, uuid, text, boolean),
    public.set_lead_year(uuid, uuid), public.academic_year_set_current(uuid), public.academic_year_save(uuid, jsonb),
    public.academic_years_list();
drop trigger if exists leads_2_guard_admission on public.leads;
drop trigger if exists leads_1_default_year on public.leads;
drop trigger if exists institutions_first_year on public.institutions;
drop trigger if exists roles_admission_default on public.roles;
drop function if exists private.leads_guard_admission(), private.leads_default_year(), private.current_year(uuid),
    private.institutions_first_year(), private.first_academic_year(uuid), private.roles_admission_default();
drop table if exists public.admission_counters, public.student_id_rules;
alter table public.leads drop column if exists admitted_at, drop column if exists admitted_by,
    drop column if exists admitted_course_id, drop column if exists admitted_batch_id, drop column if exists admitted_section_id,
    drop column if exists student_ref, drop column if exists admission_note, drop column if exists cancelled_at,
    drop column if exists cancelled_by, drop column if exists cancel_reason, drop column if exists cancel_note,
    drop column if exists academic_year_id;
drop table if exists public.batch_sections, public.academic_years;
delete from public.app_settings where key = 'admission';
delete from public.setting_definitions where key = 'admission';
update public.roles set permissions = array(select p from unnest(permissions) p
    where p not in ('year.manage', 'year.close', 'year.reopen', 'seats.manage', 'admission.cancel'));
delete from public.permissions where key in ('year.manage', 'year.close', 'year.reopen', 'seats.manage', 'admission.cancel');

create or replace function public.lead_pipeline(p_lead_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'history', coalesce((select jsonb_agg(jsonb_build_object('from', h.from_stage_id, 'to', h.to_stage_id, 'at', h.changed_at,
                                'note', h.note, 'by', p.full_name) order by h.changed_at desc, h.id desc)
                             from (select * from public.lead_stage_history where lead_id = l.id order by changed_at desc, id desc limit 50) h
                             left join public.profiles p on p.id = h.changed_by), '[]'),
        'follow_up', (select jsonb_build_object('id', f.id, 'due_at', f.due_at, 'note', f.note, 'purpose', f.purpose)
                      from public.follow_ups f where f.lead_id = l.id and f.status = 'pending'),
        'lost', case when l.lost_at is not null then jsonb_build_object('at', l.lost_at, 'note', l.lost_note,
                    'reason', (select name from public.lost_reasons where id = l.lost_reason_id),
                    'by', (select full_name from public.profiles where id = l.lost_by)) end)
    from public.leads l
    where l.id = p_lead_id and l.institution_id = public.current_institution_id() and public.is_active_member()
      and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
$$;

