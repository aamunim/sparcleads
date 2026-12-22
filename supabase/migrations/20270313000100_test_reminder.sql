-- An SMS the day before the admission test (D360, the rest of D317). Off until staff switch it on for a test.

alter table public.admission_tests add column remind_sms boolean not null default false;
-- the start the SMS was about: a test or a booked time that moves gets a new one
alter table public.test_marks add column reminded_for timestamptz;

alter table public.sms_batches drop constraint sms_batches_audience_check;
alter table public.sms_batches add constraint sms_batches_audience_check
    check (audience in ('leads', 'test', 'otp', 'rule', 'feedback', 'staff', 'test_reminder'));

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


create or replace function public.test_reminder_set(p_test_id uuid, p_on boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    t public.admission_tests := private.test_manage(p_test_id);
begin
    if coalesce(p_on, false) and (private.sms_ready(t.institution_id) is null
            or not coalesce((private.sms_cfg(t.institution_id) ->> 'enabled')::boolean, false)) then
        raise exception 'Set up SMS first (Settings → SMS).' using errcode = '22023';
    end if;
    update public.admission_tests set remind_sms = coalesce(p_on, false) where id = t.id;
end
$$;

-- From 17:00 the day before (at once for somebody added later than that) until two hours before the start.
create or replace function private.test_reminder_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    tz text;
    prov uuid;
    s public.sms_senders;
    phone text;
    pt uuid;
    gate jsonb;
    v_lang text;
    v_inst text;
    v_when text;
    body text;
    bid uuid;
    n integer := 0;
begin
    for r in
        select m.id, m.admit_card_no, m.room, t.institution_id, t.id as test_id, t.name as test, x.at, x.place,
               l.id as lead_id, l.name, l.phone, l.alt_phone
        from public.admission_tests t
        join public.test_marks m on m.test_id = t.id and m.institution_id = t.institution_id
        join public.leads l on l.id = m.lead_id
        left join public.test_slots sl on sl.id = m.slot_id
        cross join lateral (select coalesce(sl.starts_at, t.held_at) as at, coalesce(sl.place, t.centre) as place) x
        where t.remind_sms and t.status = 'draft' and not m.absent and m.marks is null
          and x.at > now() + interval '2 hours' and x.at < now() + interval '2 days'
          and m.reminded_for is distinct from x.at
          and l.deleted_at is null and l.merged_into is null and l.lost_at is null
          and now() >= (((x.at at time zone private.inst_tz(t.institution_id))::date - 1) + time '17:00')
                       at time zone private.inst_tz(t.institution_id)
        order by x.at, m.id
        limit 300
        for update of m skip locked
    loop
        prov := private.sms_ready(r.institution_id);
        s := null;
        if prov is not null and coalesce((private.sms_cfg(r.institution_id) ->> 'enabled')::boolean, false) then
            select * into s from public.sms_senders
            where institution_id = r.institution_id and provider_id = prov and is_active
            order by is_default desc, created_at limit 1;
        end if;
        -- not marked: it goes when SMS works again, if there is still time
        continue when s.id is null;
        update public.test_marks set reminded_for = r.at where id = r.id;
        phone := coalesce(public.bd_mobile(r.phone), public.bd_mobile(r.alt_phone));
        continue when phone is null;
        pt := private.contact_point(r.institution_id, 'phone', phone, true);
        gate := private.can_message(r.institution_id, pt, 'sms', 'transactional', now());
        -- quiet hours that end too near the test: no use to anybody
        continue when (gate ->> 'not_before')::timestamptz > r.at - interval '1 hour';
        gate := private.message_reserve(r.institution_id, pt, 'sms', 'transactional', 'system', r.id::text, 'test_reminder', now());
        continue when not coalesce((gate ->> 'allow')::boolean, false);

        tz := private.inst_tz(r.institution_id);
        v_lang := coalesce(private.setting(r.institution_id, 'comms_default_language') #>> '{}', 'bn');
        select case when v_lang = 'en' then i.name else coalesce(i.name_bn, i.name) end into v_inst
        from public.institutions i where i.id = r.institution_id;
        if v_lang = 'en' then
            v_when := to_char(r.at at time zone tz, 'DD/MM/YYYY, FMHH12:MI AM');
            body := format('%s: your %s is on %s%s. Admit card no. %s%s. Please bring it with you.', v_inst, r.test, v_when,
                coalesce(', ' || r.place, ''), r.admit_card_no, coalesce(', room ' || r.room, ''));
        else
            v_when := translate(to_char(r.at at time zone tz, 'DD/MM/YYYY, FMHH12:MI'), '0123456789', '০১২৩৪৫৬৭৮৯');
            v_when := replace(v_when, ', ', ', ' || case
                when extract(hour from r.at at time zone tz) < 12 then 'সকাল '
                when extract(hour from r.at at time zone tz) < 15 then 'দুপুর '
                when extract(hour from r.at at time zone tz) < 18 then 'বিকাল ' else 'সন্ধ্যা ' end);
            body := format('%s: আপনার %s %s%s। প্রবেশপত্র নম্বর %s%s। প্রবেশপত্র সঙ্গে আনুন।', v_inst, r.test, v_when,
                coalesce(', ' || r.place, ''), r.admit_card_no, coalesce(', কক্ষ ' || r.room, ''));
        end if;

        select b.id into bid from public.sms_batches b
        where b.institution_id = r.institution_id and b.audience = 'test_reminder' and b.status = 'sending'
          and b.provider_id = prov and b.sender_ref = s.id and b.name = left(r.test, 80)
          and b.created_at > now() - interval '12 hours'
        order by b.created_at desc limit 1;
        if bid is null then
            insert into public.sms_batches (institution_id, audience, name, message, sender_ref, sender_text, sender_kind, provider_id)
            values (r.institution_id, 'test_reminder', left(r.test, 80), left(body, 1000), s.id, s.sender_id, s.kind, prov)
            returning id into bid;
        end if;
        insert into public.sms_messages (institution_id, batch_id, lead_id, name, phone, body, parts, ledger_id, not_before)
        values (r.institution_id, bid, r.lead_id, left(r.name, 120), phone, body, public.sms_parts(body),
            (gate ->> 'ledger_id')::bigint, nullif(gate ->> 'not_before', '')::timestamptz);
        update public.sms_batches set total = total + 1 where id = bid;
        n := n + 1;
    end loop;
    return n;
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('test-reminder-tick', '*/10 * * * *', 'select private.test_reminder_tick()');
    end if;
end
$$;

revoke execute on function private.test_reminder_tick() from public, anon, authenticated;
revoke execute on function public.test_reminder_set(uuid, boolean) from public, anon;
grant execute on function public.test_reminder_set(uuid, boolean) to authenticated;
