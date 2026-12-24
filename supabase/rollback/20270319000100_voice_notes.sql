-- Rollback of 20270319000100_voice_notes.sql. The rows go; the audio stays in the bucket `lead-media`
-- until somebody empties and deletes the bucket in the dashboard (Storage does not allow it from SQL).
do $$
begin
    if to_regclass('storage.objects') is not null then
        execute 'drop policy if exists lead_media_add on storage.objects';
        execute 'drop policy if exists lead_media_read on storage.objects';
    end if;
end
$$;
drop function public.voice_note_delete(uuid, boolean);
drop function public.lead_voice_notes(uuid);
drop function public.voice_notes_link(uuid[], uuid);
drop function public.voice_note_add(uuid, uuid, text, integer, integer, timestamptz, uuid);
drop function public.lead_media_file_ok(text);
drop function public.lead_media_add_ok(text);
drop function private.media_uploaded(text);
drop function private.media_lead(uuid);
drop function private.voice_on(uuid);
drop trigger leads_media_merge on public.leads;
drop function private.leads_media_merge();
drop table public.lead_media;
drop function private.lead_media_gone();
drop table private.media_trash;
delete from public.lead_activity where action in ('voice_added', 'voice_deleted', 'voice_restored');
delete from public.app_settings where key = 'voice_notes';
delete from public.setting_definitions where key = 'voice_notes';
create or replace function public.recent_contact(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    cfg jsonb := private.setting(inst, 'double_call');
    win integer := least(greatest(coalesce((cfg ->> 'minutes')::int, 30), 1), 1440);
    own boolean := coalesce((cfg ->> 'own')::boolean, false);
    l public.leads;
    c record;
    n record;
    pick text;
begin
    if not coalesce((cfg ->> 'enabled')::boolean, true) then
        return null;
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        return null;
    end if;
    select cl.called_at, cl.user_id, p.full_name, cl.outcome, cl.duration_sec, cl.channel, cl.direction into c
    from public.call_logs cl left join public.profiles p on p.id = cl.user_id
    where cl.lead_id = l.id and cl.deleted_at is null and cl.called_at > now() - make_interval(mins => win)
      and (own or cl.user_id <> auth.uid())
      and (cl.channel = 'phone' or (cl.channel = 'whatsapp' and coalesce((cfg ->> 'count_whatsapp')::boolean, false)))
      and (coalesce((cfg ->> 'count_attempts')::boolean, false) or cl.outcome in ('connected', 'message'))
    order by cl.called_at desc limit 1;
    if coalesce((cfg ->> 'count_notes')::boolean, true) then
        select a.created_at, a.user_id, p.full_name into n
        from public.lead_activity a left join public.profiles p on p.id = a.user_id
        where a.lead_id = l.id and a.action = 'note_added' and a.created_at > now() - make_interval(mins => win)
          and (own or a.user_id <> auth.uid())
        order by a.created_at desc limit 1;
    end if;
    pick := case when c.called_at is null and n.created_at is null then null
                 when n.created_at is null or (c.called_at is not null and c.called_at >= n.created_at) then 'call'
                 else 'note' end;
    if pick is null then
        return null;
    end if;
    return jsonb_build_object(
        'kind', pick,
        'at', case pick when 'call' then c.called_at else n.created_at end,
        'user_id', case pick when 'call' then c.user_id else n.user_id end,
        'user_name', case pick when 'call' then c.full_name else n.full_name end,
        'minutes_ago', floor(extract(epoch from now() - case pick when 'call' then c.called_at else n.created_at end) / 60)::int,
        'window', win,
        'last_note', left(l.notes, 140),
        'call', case when c.called_at is not null then jsonb_build_object('at', c.called_at, 'user_name', c.full_name, 'outcome', c.outcome,
                    'duration_sec', c.duration_sec, 'channel', c.channel, 'direction', c.direction) end,
        'log_anyway', coalesce((cfg ->> 'log_anyway')::boolean, true));
end
$$; 

