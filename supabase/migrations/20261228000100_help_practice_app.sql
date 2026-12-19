-- Help, tours and practice mode in the app (§1.32; decisions D245). Starter help content (articles,
-- tips, three tours) the platform can edit later, practice_status() for the More → Help screen and the
-- practice banner, and practice_seed_mine() that gives each person 12 sample leads in the practice
-- space (fake 0130000 numbers, nothing is ever sent from practice).

-- ---------------------------------------------------------------------------
-- Starter content
-- ---------------------------------------------------------------------------

insert into public.help_articles (key, title_en, title_bn, body_en, body_bn, category, tags, status) values
('first-day', 'Your first day', 'আপনার প্রথম দিন',
 E'Home shows what needs you today: calls due, new leads and visits.\n\n1. Open Leads and pick a lead.\n2. Tap Call. After the call, choose what happened and set the next call.\n3. Leads you do not finish today come back on Home tomorrow.',
 E'হোমে আজকের কাজ দেখায়: যে কলগুলো বাকি, নতুন লিড আর ভিজিট।\n\n১. লিডস খুলে একটি লিড বেছে নিন।\n২. কল চাপুন। কলের পরে কী হলো তা বেছে নিন আর পরের কলের সময় দিন।\n৩. আজ যে লিড শেষ হয়নি সেগুলো কাল আবার হোমে আসবে।',
 'getting_started', '{start,home}', 'published'),
('add-lead', 'Add a lead', 'লিড যোগ করা',
 E'Tap + on the Leads tab. A name and a mobile number are enough.\n\nIf the number is already in the list, the app shows the lead so you do not add it twice. Unfinished forms are kept as drafts.',
 E'লিডস ট্যাবে + চাপুন। নাম আর মোবাইল নম্বর দিলেই হবে।\n\nনম্বরটি আগে থেকে থাকলে অ্যাপ সেই লিড দেখায়, যাতে দুবার যোগ না হয়। অসম্পূর্ণ ফর্ম খসড়া হিসেবে থাকে।',
 'leads', '{add,duplicate}', 'published'),
('after-call', 'After a call', 'কলের পরে',
 E'When you come back from a call, the app asks what happened: talked, no answer, busy or switched off.\n\nSet the next call before you leave the sheet. A lead with no next call is easy to forget.',
 E'কল থেকে ফিরলে অ্যাপ জানতে চায় কী হলো: কথা হয়েছে, ধরেনি, ব্যস্ত নাকি বন্ধ।\n\nশিট বন্ধ করার আগে পরের কলের সময় দিন। পরের কল না থাকলে লিডটি সহজে হারিয়ে যায়।',
 'calls', '{call,outcome,next}', 'published'),
('next-call', 'Next calls and follow-ups', 'পরের কল ও ফলো-আপ',
 E'Every open lead should have a next call. Home lists calls due today and the ones you missed.\n\nMove a call when the person asks you to call later; the lead keeps its history.',
 E'প্রতিটি খোলা লিডে পরের কলের সময় থাকা উচিত। হোমে আজকের কল আর বাদ পড়া কলগুলো দেখায়।\n\nকেউ পরে কল করতে বললে সময় বদলে দিন; লিডের ইতিহাস ঠিক থাকে।',
 'follow_ups', '{follow-up,reminder}', 'published'),
('stages', 'Stages and Not Now', 'ধাপ ও এখন না',
 E'Move a lead to the next stage as it moves forward: contacted, interested, campus visit and so on.\n\nIf the person is not ready, mark Not Now with a reason. Not Now leads can come back later.',
 E'লিড এগোলে পরের ধাপে নিন: যোগাযোগ হয়েছে, আগ্রহী, ক্যাম্পাস ভিজিট ইত্যাদি।\n\nকেউ এখন প্রস্তুত না হলে কারণসহ "এখন না" দিন। এই লিডগুলো পরে আবার ফিরতে পারে।',
 'leads', '{stage,not-now}', 'published'),
('admit', 'Admit a student', 'শিক্ষার্থী ভর্তি করা',
 E'Open the lead and tap Admit. Choose the course and year; the student ID is made for you.\n\nAfter admission the student appears in the Students tab with papers and fees.',
 E'লিড খুলে ভর্তি চাপুন। কোর্স আর বছর বেছে নিন; শিক্ষার্থী আইডি নিজে থেকেই তৈরি হয়।\n\nভর্তির পরে শিক্ষার্থী কাগজপত্র ও ফি-সহ শিক্ষার্থী ট্যাবে দেখাবে।',
 'admission', '{admit,student}', 'published'),
('reports-basics', 'Reading the reports', 'রিপোর্ট দেখা',
 E'Reports start with today. Change the dates at the top to see a week, a month or your own range.\n\nTeam leads see their team; admins see everyone.',
 E'রিপোর্ট আজ দিয়ে শুরু হয়। ওপরে তারিখ বদলে সপ্তাহ, মাস বা নিজের পছন্দের সময় দেখুন।\n\nটিম লিড তাঁর টিম দেখেন; অ্যাডমিন সবাইকে দেখেন।',
 'reports', '{reports,dates}', 'published'),
('calls-not-saving', 'Calls are not being saved', 'কল সেভ হচ্ছে না',
 E'Open More → Call sync. If it asks for the call log permission, allow it.\n\nTurn off battery saving for the app, and check that the phone has the internet now and then.',
 E'আরও → কল সিঙ্ক খুলুন। কল লগের অনুমতি চাইলে দিন।\n\nঅ্যাপের জন্য ব্যাটারি সেভিং বন্ধ করুন, আর মাঝে মাঝে ইন্টারনেট আছে কিনা দেখুন।',
 'troubleshooting', '{call-sync,permission}', 'published')
on conflict (key) do nothing;

insert into public.help_tips (tip_key, title_en, title_bn, body_en, body_bn, article_key) values
('home.next_calls', 'Calls due', 'বাকি কল', 'Calls due today are at the top of Home. Clear them first.', 'আজকের বাকি কলগুলো হোমের ওপরে থাকে। আগে এগুলো শেষ করুন।', 'next-call'),
('leads.search', 'Find a lead fast', 'দ্রুত লিড খুঁজুন', 'Type part of a name or the last digits of a number in the search box.', 'সার্চে নামের অংশ বা নম্বরের শেষের কয়েকটি সংখ্যা লিখুন।', 'add-lead'),
('lead.next_call', 'Always set a next call', 'সবসময় পরের কল দিন', 'A lead with no next call does not come back on Home.', 'পরের কল না দিলে লিডটি হোমে আর ফিরে আসে না।', 'after-call'),
('lead.not_now', 'Not Now is not lost', '"এখন না" মানে হারানো নয়', 'Give a reason; many Not Now leads come back next season.', 'কারণ লিখুন; অনেক "এখন না" লিড পরের সেশনে ফিরে আসে।', 'stages')
on conflict (tip_key) do nothing;

insert into public.help_tours (key, roles, screen, steps) values
('home', '{}', 'home', '[
  {"anchor": "home.today", "title_en": "Your day", "title_bn": "আপনার দিন", "body_en": "Home shows calls due, new leads and visits for today.", "body_bn": "হোমে আজকের বাকি কল, নতুন লিড আর ভিজিট দেখায়।"},
  {"anchor": "home.tabs", "title_en": "Leads tab", "title_bn": "লিডস ট্যাব", "body_en": "All your leads, with search, filters and the + button to add one.", "body_bn": "আপনার সব লিড, সার্চ, ফিল্টার আর নতুন লিড যোগ করার + বোতাম।"},
  {"anchor": "home.inbox", "title_en": "Notifications", "title_bn": "নোটিফিকেশন", "body_en": "The bell shows new leads given to you and other updates.", "body_bn": "ঘণ্টায় আপনাকে দেওয়া নতুন লিড আর অন্য খবর দেখায়।"},
  {"anchor": "home.more", "title_en": "Help is in More", "title_bn": "সাহায্য আরও-তে", "body_en": "More → Help has short guides and these tours again.", "body_bn": "আরও → সাহায্যে ছোট গাইড আর এই ট্যুরগুলো আবার পাবেন।"}
]'),
('leads', '{}', 'leads', '[
  {"anchor": "leads.search", "title_en": "Search", "title_bn": "সার্চ", "body_en": "Find a lead by name or by the last digits of a number.", "body_bn": "নাম বা নম্বরের শেষ কয়েকটি সংখ্যা দিয়ে লিড খুঁজুন।"},
  {"anchor": "leads.filters", "title_en": "Filters", "title_bn": "ফিল্টার", "body_en": "Show only today''s calls, a stage or a course.", "body_bn": "শুধু আজকের কল, কোনো ধাপ বা কোর্স দেখুন।"},
  {"anchor": "leads.add", "title_en": "Add a lead", "title_bn": "লিড যোগ করুন", "body_en": "Tap + and type a name and a mobile number.", "body_bn": "+ চেপে নাম আর মোবাইল নম্বর দিন।"}
]'),
('lead', '{}', 'lead', '[
  {"anchor": "lead.call", "title_en": "Call", "title_bn": "কল", "body_en": "Tap Call; when you come back, say what happened.", "body_bn": "কল চাপুন; ফিরে এসে কী হলো তা জানান।"},
  {"anchor": "lead.next", "title_en": "Next call", "title_bn": "পরের কল", "body_en": "Set when to call again so the lead comes back on Home.", "body_bn": "আবার কখন কল করবেন তা দিন, যাতে লিডটি হোমে ফিরে আসে।"},
  {"anchor": "lead.stage", "title_en": "Stage", "title_bn": "ধাপ", "body_en": "Move the lead forward, or mark Not Now with a reason.", "body_bn": "লিড এগিয়ে নিন, অথবা কারণসহ \"এখন না\" দিন।"}
]')
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- Practice mode for the app
-- ---------------------------------------------------------------------------

-- The checklist ticks from what the person did in the practice space; kept on the live institution.
create or replace function private.practice_tick(p_space uuid, p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if exists (select 1 from public.call_logs c where c.institution_id = p_space and c.user_id = p_user) then
        perform private.practice_task_done(p_space, p_user, 'call_new_lead');
    end if;
    if exists (select 1 from public.leads l where l.institution_id = p_space and l.assigned_to = p_user
               and l.deleted_at is null and l.next_follow_up_at is not null) then
        perform private.practice_task_done(p_space, p_user, 'set_next_call');
    end if;
    if exists (select 1 from public.leads l join public.pipeline_stages s on s.id = l.stage_id
               where l.institution_id = p_space and l.assigned_to = p_user and l.deleted_at is null and s.key = 'campus_visit') then
        perform private.practice_task_done(p_space, p_user, 'move_to_visit');
    end if;
    if exists (select 1 from public.leads l join public.pipeline_stages s on s.id = l.stage_id
               where l.institution_id = p_space and l.assigned_to = p_user and l.deleted_at is null and s.key = 'not_now') then
        perform private.practice_task_done(p_space, p_user, 'mark_not_now');
    end if;
end
$$;

-- What More → Help and the practice banner show: whether practice can be opened, whether this is the
-- practice space (and the live one to go back to), the checklist and how many sample leads are mine.
create or replace function public.practice_status()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    here public.institutions;
    live public.institutions;
    help jsonb;
    in_practice boolean;
begin
    select * into here from public.institutions where id = public.current_institution_id();
    if here.id is null or not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    in_practice := here.practice_of is not null;
    if in_practice then
        select * into live from public.institutions where id = here.practice_of;
        perform private.practice_tick(here.id, auth.uid());
    else
        live := here;
    end if;
    help := private.setting(live.id, 'help');
    return jsonb_build_object(
        'in_practice', in_practice,
        'available', in_practice or (coalesce((help ->> 'practice_on')::boolean, true) and public.module_on('practice')
            and public.institution_writable()),
        'checklist_on', coalesce((help ->> 'practice_checklist_on')::boolean, true),
        'live_id', live.id,
        'live_name', live.name,
        'live_name_bn', live.name_bn,
        'tasks', coalesce((select jsonb_object_agg(p.task, p.done_at) from public.practice_progress p
                           where p.institution_id = live.id and p.user_id = auth.uid()), '{}'),
        'my_leads', case when in_practice then (select count(*) from public.leads l where l.institution_id = here.id
                        and l.assigned_to = auth.uid() and l.deleted_at is null) else 0 end
    );
end
$$;

-- Inside practice: gives me 12 sample leads when I have none. p_fresh first puts my sample leads in the
-- trash (Reset my practice). Numbers come from the reserved fake range, so nothing can reach anyone.
create or replace function public.practice_seed_mine(p_fresh boolean default false)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    space public.institutions;
    first_stage uuid;
    base integer;
    added integer := 0;
    names text[] := array['Rahim Uddin', 'Nusrat Jahan', 'Tanvir Hasan', 'Sumaiya Akter', 'Arif Hossain', 'Mim Rahman',
        'Sakib Ahmed', 'Farzana Islam', 'Imran Kabir', 'Jannatul Ferdous', 'Rakib Hasan', 'Tasnim Chowdhury'];
begin
    select * into space from public.institutions where id = public.current_institution_id();
    if space.practice_of is null or not public.is_active_member() then
        raise exception 'Only inside practice mode.' using errcode = '42501';
    end if;
    if p_fresh then
        update public.leads set deleted_at = now(), deleted_by = auth.uid()
        where institution_id = space.id and assigned_to = auth.uid() and deleted_at is null;
    end if;
    if exists (select 1 from public.leads where institution_id = space.id and assigned_to = auth.uid() and deleted_at is null) then
        return 0;
    end if;
    select id into first_stage from public.pipeline_stages
    where institution_id = space.id and is_active and kind = 'open' order by sort_order limit 1;
    select count(*) into base from public.leads where institution_id = space.id;
    if first_stage is null or base > 9000 then
        raise exception 'Practice is full. Ask an admin to reset it.' using errcode = '55000';
    end if;
    insert into public.leads (institution_id, name, phone, stage_id, assigned_to, assignment_method, created_by, is_demo, created_at)
    select space.id, names[g], '0130000' || lpad((base + g)::text, 4, '0'), first_stage, auth.uid(), 'system', auth.uid(), true,
        now() - make_interval(hours => g * 5)
    from generate_series(1, 12) g;
    get diagnostics added = row_count;
    update public.institutions set last_used_at = now() where id = space.id;
    return added;
end
$$;

revoke execute on function public.practice_status(), public.practice_seed_mine(boolean) from public, anon;
grant execute on function public.practice_status(), public.practice_seed_mine(boolean) to authenticated;
revoke execute on function private.practice_tick(uuid, uuid) from public, anon, authenticated;
