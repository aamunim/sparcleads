-- Rollback of D360: no SMS before the admission test.

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule(jobname) from cron.job where jobname = 'test-reminder-tick';
    end if;
end
$$;
drop function if exists private.test_reminder_tick();
drop function if exists public.test_reminder_set(uuid, boolean);

create or replace function private.test_row(t public.admission_tests)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', t.id, 'name', t.name, 'held_at', t.held_at, 'centre', t.centre, 'rooms', t.rooms,
        'capacity', t.capacity, 'total_marks', t.total_marks, 'tie_rule', t.tie_rule, 'card_prefix', t.card_prefix,
        'status', t.status, 'public_token', t.public_token, 'booking_open', t.booking_open, 'change_hours', t.change_hours, 'remind_sms', t.remind_sms,
        'slots', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'starts_at', s.starts_at, 'place', s.place, 'capacity', s.capacity,
                'booked', (select count(*) from public.test_marks m where m.slot_id = s.id)) order by s.starts_at, s.place)
            from public.test_slots s where s.test_id = t.id), '[]'),
        'course_id', t.course_id, 'course', c.name, 'course_bn', c.name_bn, 'academic_year_id', t.academic_year_id, 'year', y.name,
        'counts', (select jsonb_build_object('candidates', count(*), 'marked', count(*) filter (where m.marks is not null),
                'absent', count(*) filter (where m.absent)) from public.test_marks m where m.test_id = t.id),
        'merit', (select jsonb_build_object('id', ml.id, 'cut_off', ml.cut_off, 'seats', ml.seats, 'waitlist', ml.waitlist,
                'offer_until', ml.offer_until, 'published_at', ml.published_at,
                'selected', (select count(*) from jsonb_array_elements(ml.list) x where x ->> 'status' = 'selected'),
                'waiting', (select count(*) from jsonb_array_elements(ml.list) x where x ->> 'status' = 'waitlist'))
            from public.merit_lists ml where ml.test_id = t.id and ml.is_current))
    from public.courses c
    left join public.academic_years y on y.id = t.academic_year_id
    where c.id = t.course_id
$$; 


update public.sms_batches set audience = 'staff' where audience = 'test_reminder';
alter table public.sms_batches drop constraint sms_batches_audience_check;
alter table public.sms_batches add constraint sms_batches_audience_check
    check (audience in ('leads', 'test', 'otp', 'rule', 'feedback', 'staff'));
alter table public.test_marks drop column reminded_for;
alter table public.admission_tests drop column remind_sms;
