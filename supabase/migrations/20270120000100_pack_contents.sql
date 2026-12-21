-- Presets bring lead fields, message templates and draft rules (§0.13.8, D286). Every pack goes to 0.2.0
-- with a few type-specific lead fields, two shared Bangla templates and starter rules. Like stages, they
-- are only added: a field with the same key, a shared template with the same name, or a rule from the
-- same starter is kept as it is. Rules arrive as drafts; the pack never switches one on.

insert into public.config_packs (pack_id, version, name_en, name_bn, json, checksum) values
    ('kg', '0.2.0', 'Kindergarten / pre-school', 'কিন্ডারগার্টেন / প্রি-স্কুল',
     '{"pack_id": "kg", "version": "0.2.0", "name_en": "Kindergarten / pre-school", "name_bn": "কিন্ডারগার্টেন / প্রি-স্কুল", "modules": ["lead_bank", "referrals", "admission_tests", "merit_offers"], "pipeline": [{"key": "new", "name_en": "New", "name_bn": "নতুন", "kind": "open"}, {"key": "contacted", "name_en": "Contacted", "name_bn": "যোগাযোগ হয়েছে", "kind": "open"}, {"key": "school_tour", "name_en": "School tour", "name_bn": "স্কুল ট্যুর", "kind": "open"}, {"key": "assessment", "name_en": "Assessment", "name_bn": "মূল্যায়ন", "kind": "open"}, {"key": "seat_offered", "name_en": "Seat offered", "name_bn": "আসন দেওয়া হয়েছে", "kind": "open"}, {"key": "admitted", "name_en": "Admitted", "name_bn": "ভর্তি", "kind": "won"}, {"key": "not_now", "name_en": "Not now", "name_bn": "এখন না", "kind": "lost"}], "fields": [{"entity": "lead", "key": "child_age", "type": "integer", "label_en": "Age of the child (years)", "label_bn": "শিশুর বয়স (বছর)", "show_on_card": true}, {"entity": "lead", "key": "current_school", "type": "text", "label_en": "Current playgroup or school", "label_bn": "বর্তমান প্লেগ্রুপ বা স্কুল"}, {"entity": "lead", "key": "needs_transport", "type": "yes_no", "label_en": "Needs school transport", "label_bn": "স্কুলের গাড়ি লাগবে"}], "templates": [{"name": "সাক্ষাৎকারের দিন", "category": "admission", "body": "আসসালামু আলাইকুম, {institute} থেকে {my_name} বলছি। {first_name}-এর ভর্তির সাক্ষাৎকারের দিন জানতে কল করুন: {my_phone}"}, {"name": "শিশুকে নিয়ে ক্যাম্পাস দেখুন", "category": "visit", "body": "{first_name}-কে নিয়ে একদিন আমাদের ক্যাম্পাস ঘুরে যান।\nঠিকানা: {address}\nম্যাপ: {map_link}\nঅফিস: {office_phone}"}], "rules": [{"starter": "welcome_sms"}, {"starter": "no_show_call"}, {"starter": "papers_reminder"}]}',
     'pending'),
    ('school', '0.2.0', 'Primary / high school', 'প্রাথমিক / হাই স্কুল',
     '{"pack_id": "school", "version": "0.2.0", "name_en": "Primary / high school", "name_bn": "প্রাথমিক / হাই স্কুল", "modules": ["lead_bank", "referrals", "lottery", "admission_tests", "merit_offers", "events"], "pipeline": [{"key": "new", "name_en": "New", "name_bn": "নতুন", "kind": "open"}, {"key": "contacted", "name_en": "Contacted", "name_bn": "যোগাযোগ হয়েছে", "kind": "open"}, {"key": "form_bought", "name_en": "Form bought", "name_bn": "ফর্ম কিনেছে", "kind": "open"}, {"key": "form_submitted", "name_en": "Form submitted", "name_bn": "ফর্ম জমা দিয়েছে", "kind": "open"}, {"key": "test_lottery", "name_en": "Test / lottery", "name_bn": "পরীক্ষা / লটারি", "kind": "open"}, {"key": "selected", "name_en": "Selected", "name_bn": "নির্বাচিত", "kind": "open"}, {"key": "admitted", "name_en": "Admitted", "name_bn": "ভর্তি", "kind": "won"}, {"key": "not_now", "name_en": "Not now", "name_bn": "এখন না", "kind": "lost"}], "fields": [{"entity": "lead", "key": "current_class", "type": "text", "label_en": "Current class", "label_bn": "বর্তমান শ্রেণি", "show_on_card": true}, {"entity": "lead", "key": "previous_school", "type": "text", "label_en": "Previous school", "label_bn": "আগের স্কুল"}, {"entity": "lead", "key": "needs_transport", "type": "yes_no", "label_en": "Needs school transport", "label_bn": "স্কুলের গাড়ি লাগবে"}], "templates": [{"name": "লটারির ফল", "category": "admission", "body": "{first_name}, {institute}-এর ভর্তি লটারির ফল আর পরের ধাপ জানতে কল করুন: {my_phone}"}, {"name": "ফর্ম জমার শেষ সময়", "category": "follow_up", "body": "{first_name}, {course}-এ ভর্তির ফর্ম জমা দেওয়ার শেষ সময় কাছে। কোনো প্রশ্ন থাকলে কল করুন: {my_phone}"}], "rules": [{"starter": "welcome_sms"}, {"starter": "no_show_call"}, {"starter": "form_fee_stage"}, {"starter": "papers_reminder"}]}',
     'pending'),
    ('college', '0.2.0', 'College (HSC / degree)', 'কলেজ (এইচএসসি / ডিগ্রি)',
     '{"pack_id": "college", "version": "0.2.0", "name_en": "College (HSC / degree)", "name_bn": "কলেজ (এইচএসসি / ডিগ্রি)", "modules": ["lead_bank", "referrals", "merit_offers", "events"], "pipeline": [{"key": "new", "name_en": "New", "name_bn": "নতুন", "kind": "open"}, {"key": "contacted", "name_en": "Contacted", "name_bn": "যোগাযোগ হয়েছে", "kind": "open"}, {"key": "board_applied", "name_en": "Applied on the board portal", "name_bn": "বোর্ডে আবেদন করেছে", "kind": "open"}, {"key": "nominated", "name_en": "Nominated", "name_bn": "নির্বাচিত হয়েছে", "kind": "open"}, {"key": "migration", "name_en": "Migration round", "name_bn": "মাইগ্রেশন", "kind": "open"}, {"key": "admitted", "name_en": "Admitted", "name_bn": "ভর্তি", "kind": "won"}, {"key": "not_now", "name_en": "Not now", "name_bn": "এখন না", "kind": "lost"}], "fields": [{"entity": "lead", "key": "ssc_gpa", "type": "decimal", "label_en": "SSC GPA", "label_bn": "এসএসসি জিপিএ", "show_on_card": true}, {"entity": "lead", "key": "ssc_group", "type": "dropdown", "label_en": "SSC group", "label_bn": "এসএসসি বিভাগ", "config": {"options": [{"key": "science", "label_en": "Science", "label_bn": "বিজ্ঞান"}, {"key": "business", "label_en": "Business studies", "label_bn": "ব্যবসায় শিক্ষা"}, {"key": "humanities", "label_en": "Humanities", "label_bn": "মানবিক"}]}}, {"entity": "lead", "key": "ssc_board", "type": "dropdown", "label_en": "SSC board", "label_bn": "এসএসসি বোর্ড", "config": {"options": [{"key": "dhaka", "label_en": "Dhaka", "label_bn": "ঢাকা"}, {"key": "rajshahi", "label_en": "Rajshahi", "label_bn": "রাজশাহী"}, {"key": "chattogram", "label_en": "Chattogram", "label_bn": "চট্টগ্রাম"}, {"key": "cumilla", "label_en": "Cumilla", "label_bn": "কুমিল্লা"}, {"key": "jashore", "label_en": "Jashore", "label_bn": "যশোর"}, {"key": "barishal", "label_en": "Barishal", "label_bn": "বরিশাল"}, {"key": "sylhet", "label_en": "Sylhet", "label_bn": "সিলেট"}, {"key": "dinajpur", "label_en": "Dinajpur", "label_bn": "দিনাজপুর"}, {"key": "mymensingh", "label_en": "Mymensingh", "label_bn": "ময়মনসিংহ"}, {"key": "madrasah", "label_en": "Madrasah", "label_bn": "মাদ্রাসা"}, {"key": "technical", "label_en": "Technical", "label_bn": "কারিগরি"}]}}, {"entity": "lead", "key": "needs_hostel", "type": "yes_no", "label_en": "Needs hostel", "label_bn": "হোস্টেল লাগবে"}], "templates": [{"name": "এসএসসি ফলের পরে", "category": "follow_up", "body": "অভিনন্দন {first_name}! {institute}-এ {course}-এ ভর্তির সুযোগ নিয়ে কথা বলতে কল করুন: {my_phone}"}, {"name": "অনলাইন আবেদনে সাহায্য", "category": "admission", "body": "{first_name}, কলেজে অনলাইন আবেদনে সাহায্য লাগলে আমাদের অফিসে আসুন বা কল করুন: {my_phone}\nঠিকানা: {address}"}], "rules": [{"starter": "welcome_sms"}, {"starter": "speed_escalate"}, {"starter": "papers_reminder"}]}',
     'pending'),
    ('polytechnic', '0.2.0', 'Polytechnic / diploma', 'পলিটেকনিক / ডিপ্লোমা',
     '{"pack_id": "polytechnic", "version": "0.2.0", "name_en": "Polytechnic / diploma", "name_bn": "পলিটেকনিক / ডিপ্লোমা", "modules": ["lead_bank", "referrals", "merit_offers", "events"], "pipeline": [{"key": "new", "name_en": "New", "name_bn": "নতুন", "kind": "open"}, {"key": "contacted", "name_en": "Contacted", "name_bn": "যোগাযোগ হয়েছে", "kind": "open"}, {"key": "counselling", "name_en": "Counselling", "name_bn": "কাউন্সেলিং", "kind": "open"}, {"key": "bteb_applied", "name_en": "Applied on BTEB", "name_bn": "বিটিইবি-তে আবেদন", "kind": "open"}, {"key": "merit_list", "name_en": "On the merit list", "name_bn": "মেধা তালিকায়", "kind": "open"}, {"key": "admitted", "name_en": "Admitted", "name_bn": "ভর্তি", "kind": "won"}, {"key": "not_now", "name_en": "Not now", "name_bn": "এখন না", "kind": "lost"}], "fields": [{"entity": "lead", "key": "ssc_gpa", "type": "decimal", "label_en": "SSC GPA", "label_bn": "এসএসসি জিপিএ"}, {"entity": "lead", "key": "preferred_technology", "type": "text", "label_en": "Preferred technology", "label_bn": "পছন্দের টেকনোলজি", "show_on_card": true}, {"entity": "lead", "key": "needs_hostel", "type": "yes_no", "label_en": "Needs hostel", "label_bn": "হোস্টেল লাগবে"}], "templates": [{"name": "টেকনোলজি বাছাইয়ে সাহায্য", "category": "follow_up", "body": "{first_name}, কোন টেকনোলজি আপনার জন্য ভালো হবে তা নিয়ে কথা বলতে কল করুন: {my_phone}"}, {"name": "ভর্তি পরীক্ষার তথ্য", "category": "admission", "body": "{first_name}, {institute}-এর ভর্তি পরীক্ষার তারিখ ও প্রস্তুতির তথ্য জানতে কল করুন: {my_phone}"}], "rules": [{"starter": "welcome_sms"}, {"starter": "no_show_call"}, {"starter": "papers_reminder"}]}',
     'pending'),
    ('university', '0.2.0', 'Private university', 'বেসরকারি বিশ্ববিদ্যালয়',
     '{"pack_id": "university", "version": "0.2.0", "name_en": "Private university", "name_bn": "বেসরকারি বিশ্ববিদ্যালয়", "modules": ["lead_bank", "referrals", "merit_offers", "admission_tests", "events", "credits", "scorecard"], "pipeline": [{"key": "new", "name_en": "New", "name_bn": "নতুন", "kind": "open"}, {"key": "contacted", "name_en": "Contacted", "name_bn": "যোগাযোগ হয়েছে", "kind": "open"}, {"key": "counselling", "name_en": "Counselling", "name_bn": "কাউন্সেলিং", "kind": "open"}, {"key": "applied", "name_en": "Applied", "name_bn": "আবেদন করেছে", "kind": "open"}, {"key": "test_viva", "name_en": "Test / viva", "name_bn": "পরীক্ষা / ভাইভা", "kind": "open"}, {"key": "offer", "name_en": "Offer made", "name_bn": "অফার দেওয়া হয়েছে", "kind": "open"}, {"key": "admitted", "name_en": "Admitted", "name_bn": "ভর্তি", "kind": "won"}, {"key": "not_now", "name_en": "Not now", "name_bn": "এখন না", "kind": "lost"}], "fields": [{"entity": "lead", "key": "hsc_gpa", "type": "decimal", "label_en": "HSC GPA", "label_bn": "এইচএসসি জিপিএ", "show_on_card": true}, {"entity": "lead", "key": "ssc_gpa", "type": "decimal", "label_en": "SSC GPA", "label_bn": "এসএসসি জিপিএ"}, {"entity": "lead", "key": "hsc_group", "type": "dropdown", "label_en": "HSC group", "label_bn": "এইচএসসি বিভাগ", "config": {"options": [{"key": "science", "label_en": "Science", "label_bn": "বিজ্ঞান"}, {"key": "business", "label_en": "Business studies", "label_bn": "ব্যবসায় শিক্ষা"}, {"key": "humanities", "label_en": "Humanities", "label_bn": "মানবিক"}]}}, {"entity": "lead", "key": "wants_scholarship", "type": "yes_no", "label_en": "Asks about scholarship", "label_bn": "বৃত্তি জানতে চান"}], "templates": [{"name": "বৃত্তি ও ছাড়", "category": "fee", "body": "{first_name}, {institute}-এ ফলাফলের ভিত্তিতে বৃত্তি ও ছাড় আছে। আপনার জিপিএ নিয়ে কথা বলতে কল করুন: {my_phone}"}, {"name": "আবেদনের ফর্ম ফি", "category": "fee", "body": "{first_name}, {course}-এ আবেদনের ফর্ম ফি জমা দিলেই আপনার আবেদন শুরু হবে।\nফি: {fee}\nসাহায্য লাগলে: {my_phone}"}], "rules": [{"starter": "welcome_sms"}, {"starter": "speed_escalate"}, {"starter": "form_fee_stage"}, {"starter": "papers_reminder"}]}',
     'pending'),
    ('coaching', '0.2.0', 'Coaching / training', 'কোচিং / প্রশিক্ষণ',
     '{"pack_id": "coaching", "version": "0.2.0", "name_en": "Coaching / training", "name_bn": "কোচিং / প্রশিক্ষণ", "modules": ["lead_bank", "referrals", "credits", "scorecard"], "pipeline": [{"key": "new", "name_en": "New", "name_bn": "নতুন", "kind": "open"}, {"key": "contacted", "name_en": "Contacted", "name_bn": "যোগাযোগ হয়েছে", "kind": "open"}, {"key": "interested", "name_en": "Interested", "name_bn": "আগ্রহী", "kind": "open"}, {"key": "demo_class", "name_en": "Demo class", "name_bn": "ডেমো ক্লাস", "kind": "open"}, {"key": "admitted", "name_en": "Admitted", "name_bn": "ভর্তি", "kind": "won"}, {"key": "not_now", "name_en": "Not now", "name_bn": "এখন না", "kind": "lost"}], "fields": [{"entity": "lead", "key": "current_class", "type": "text", "label_en": "Current class", "label_bn": "বর্তমান শ্রেণি", "show_on_card": true}, {"entity": "lead", "key": "target_exam", "type": "text", "label_en": "Target exam", "label_bn": "লক্ষ্য পরীক্ষা"}, {"entity": "lead", "key": "preferred_shift", "type": "dropdown", "label_en": "Preferred time", "label_bn": "পছন্দের সময়", "config": {"options": [{"key": "morning", "label_en": "Morning", "label_bn": "সকাল"}, {"key": "afternoon", "label_en": "Afternoon", "label_bn": "দুপুর"}, {"key": "evening", "label_en": "Evening", "label_bn": "সন্ধ্যা"}]}}], "templates": [{"name": "ফ্রি ডেমো ক্লাস", "category": "visit", "body": "{first_name}, {institute}-এ {course}-এর একটি ফ্রি ডেমো ক্লাসে আসুন। সময় জানতে কল করুন: {my_phone}\nঠিকানা: {address}"}, {"name": "নতুন ব্যাচ শুরু", "category": "follow_up", "body": "{first_name}, {course}-এর নতুন ব্যাচ শীঘ্রই শুরু হচ্ছে। সিট সীমিত। কল করুন: {my_phone}"}], "rules": [{"starter": "welcome_sms"}, {"starter": "no_show_call"}, {"starter": "revive_not_now"}]}',
     'pending');

-- What a pack would add, with what the institution already has marked (the preview and the result).
create or replace function private.pack_plan(p_inst uuid, p_pack public.config_packs)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'pack_id', p_pack.pack_id, 'version', p_pack.version, 'name_en', p_pack.name_en, 'name_bn', p_pack.name_bn,
        'modules', coalesce((select jsonb_agg(jsonb_build_object('key', m.key, 'name_en', m.name_en, 'name_bn', m.name_bn,
                        'added', not private.module_enabled(p_inst, m.key)) order by x.ord)
                    from jsonb_array_elements_text(p_pack.json -> 'modules') with ordinality as x(key, ord)
                    join public.modules m on m.key = x.key), '[]'),
        'stages', coalesce((select jsonb_agg(jsonb_build_object('key', s.value ->> 'key', 'name_en', s.value ->> 'name_en',
                        'name_bn', s.value ->> 'name_bn', 'kind', coalesce(s.value ->> 'kind', 'open'),
                        'exists', private.pack_stage_id(p_inst, s.value) is not null) order by s.ord)
                    from jsonb_array_elements(p_pack.json -> 'pipeline') with ordinality as s(value, ord)), '[]'),
        'fields', coalesce((select jsonb_agg(jsonb_build_object('key', f.value ->> 'key', 'type', f.value ->> 'type',
                        'label_en', f.value ->> 'label_en', 'label_bn', f.value ->> 'label_bn',
                        'exists', exists (select 1 from public.custom_field_defs d where d.institution_id = p_inst
                                          and d.entity = coalesce(f.value ->> 'entity', 'lead') and d.key = f.value ->> 'key'))
                        order by f.ord)
                    from jsonb_array_elements(coalesce(p_pack.json -> 'fields', '[]')) with ordinality as f(value, ord)), '[]'),
        'templates', coalesce((select jsonb_agg(jsonb_build_object('name', t.value ->> 'name', 'category', t.value ->> 'category',
                        'exists', exists (select 1 from public.message_templates m where m.institution_id = p_inst and m.is_shared
                                          and lower(btrim(m.name)) = lower(btrim(t.value ->> 'name'))))
                        order by t.ord)
                    from jsonb_array_elements(coalesce(p_pack.json -> 'templates', '[]')) with ordinality as t(value, ord)), '[]'),
        -- a starter that needs something the institution lacks (form_fee_stage without an Applied stage) is left out
        'rules', coalesce((select jsonb_agg(x.j order by x.ord) from (
                    select r.ord, case when ex.name is not null
                                       then jsonb_build_object('key', r.key, 'name_en', ex.name, 'name_bn', ex.name, 'exists', true)
                                       else jsonb_build_object('key', r.key, 'name_en', st ->> 'name_en', 'name_bn', st ->> 'name_bn',
                                                               'exists', false) end as j
                    from (select e.value ->> 'starter' as key, e.ord
                          from jsonb_array_elements(coalesce(p_pack.json -> 'rules', '[]')) with ordinality as e(value, ord)) r
                    left join lateral (select name from public.rules where institution_id = p_inst and starter_key = r.key) ex on true
                    left join lateral (select s as st from jsonb_array_elements(private.rule_starters(p_inst)) s
                                       where s ->> 'key' = r.key) av on true
                    where ex.name is not null or av.st is not null) x), '[]'))
$$;

-- Apply a pack to a level (§1.30.6, D225, D286): modules, stages, then lead fields, shared templates and
-- draft rules. One transaction, add-only, idempotent by (level, pack, version).
create or replace function public.apply_pack(p_level_key text, p_pack_id text, p_preview boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    pack public.config_packs;
    lvl public.institution_levels;
    plan jsonb;
    s record;
    prev_sort integer := 0;
    found_id uuid;
    colours text[] := array['#0EA5E9', '#6366F1', '#8B5CF6', '#F59E0B', '#F97316', '#14B8A6', '#EC4899', '#10B981'];
    added_modules text[] := '{}';
    added_stages text[] := '{}';
    added_fields text[] := '{}';
    added_templates text[] := '{}';
    added_rules text[] := '{}';
    next_sort integer;
    rule public.rules;
    def jsonb;
begin
    if not public.can_write() or not public.has_permission('onboarding.manage') then
        raise exception 'Only the owner can apply a setup pack.' using errcode = '42501';
    end if;
    select * into pack from public.config_packs where pack_id = p_pack_id order by published_at desc, version desc limit 1;
    if pack.pack_id is null then
        raise exception 'This setup pack is not available yet.' using errcode = 'P0002';
    end if;
    if p_level_key is not null then
        select * into lvl from public.institution_levels where institution_id = inst and key = p_level_key;
    end if;
    if lvl.id is null and (p_level_key is not null or not p_preview) then
        raise exception 'Choose the type first.' using errcode = '22023';
    end if;
    plan := private.pack_plan(inst, pack);
    if p_preview then
        return plan || jsonb_build_object(
            'modules_added', coalesce((select jsonb_agg(m ->> 'key') from jsonb_array_elements(plan -> 'modules') m
                                       where (m ->> 'added')::boolean), '[]'),
            'stages_added', (select count(*) from jsonb_array_elements(plan -> 'stages') x
                             where not (x ->> 'exists')::boolean and x ->> 'kind' = 'open'),
            'fields_added', (select count(*) from jsonb_array_elements(plan -> 'fields') x where not (x ->> 'exists')::boolean),
            'templates_added', (select count(*) from jsonb_array_elements(plan -> 'templates') x where not (x ->> 'exists')::boolean),
            'rules_added', (select count(*) from jsonb_array_elements(plan -> 'rules') x where not (x ->> 'exists')::boolean),
            'already_applied', coalesce(lvl.pack_id = pack.pack_id and lvl.pack_version = pack.version, false));
    end if;
    if lvl.pack_id = pack.pack_id and lvl.pack_version = pack.version then
        return plan || jsonb_build_object('modules_added', '[]'::jsonb, 'stages_added', 0, 'fields_added', 0,
            'templates_added', 0, 'rules_added', 0, 'already_applied', true);
    end if;

    for s in select m ->> 'key' as key from jsonb_array_elements(plan -> 'modules') m where (m ->> 'added')::boolean loop
        insert into public.institution_modules (institution_id, module_key, enabled, changed_by)
        values (inst, s.key, true, auth.uid())
        on conflict (institution_id, module_key) do update set enabled = true, changed_by = auth.uid(), changed_at = now();
        added_modules := added_modules || s.key;
    end loop;

    -- New open stages go right after the pack stage before them (one the institution has, or one just added);
    -- later stages move down one place when the spot is taken.
    -- Won and lost stages are never added: every institution has its own Admitted and Not Now.
    for s in select x.value, x.ord from jsonb_array_elements(pack.json -> 'pipeline') with ordinality as x(value, ord) loop
        found_id := private.pack_stage_id(inst, s.value);
        if found_id is not null then
            select sort_order into prev_sort from public.pipeline_stages where id = found_id;
        elsif coalesce(s.value ->> 'kind', 'open') = 'open' then
            prev_sort := prev_sort + 1;
            if exists (select 1 from public.pipeline_stages where institution_id = inst and sort_order = prev_sort) then
                update public.pipeline_stages set sort_order = sort_order + 1
                where institution_id = inst and sort_order >= prev_sort;
            end if;
            insert into public.pipeline_stages (institution_id, key, name, name_bn, kind, color, sort_order)
            values (inst, s.value ->> 'key', s.value ->> 'name_en', s.value ->> 'name_bn', 'open',
                    colours[1 + (cardinality(added_stages) % array_length(colours, 1))], prev_sort);
            added_stages := added_stages || (s.value ->> 'key');
        end if;
    end loop;

    -- Lead fields go after the institution's own, checked like a field saved by hand.
    next_sort := coalesce((select max(sort) from public.custom_field_defs where institution_id = inst and entity = 'lead'), 0);
    for s in select f.value from jsonb_array_elements(coalesce(pack.json -> 'fields', '[]')) with ordinality as f(value, ord)
             order by f.ord loop
        if not exists (select 1 from public.custom_field_defs where institution_id = inst
                       and entity = coalesce(s.value ->> 'entity', 'lead') and key = s.value ->> 'key') then
            next_sort := next_sort + 1;
            insert into public.custom_field_defs (institution_id, entity, key, type, label_en, label_bn, config, show_on_card, sort,
                created_by)
            values (inst, coalesce(s.value ->> 'entity', 'lead'), s.value ->> 'key', s.value ->> 'type', s.value ->> 'label_en',
                s.value ->> 'label_bn',
                private.check_field(inst, coalesce(s.value ->> 'entity', 'lead'), s.value ->> 'key', s.value ->> 'type',
                                    coalesce(s.value -> 'config', '{}')),
                coalesce((s.value ->> 'show_on_card')::boolean, false), next_sort, auth.uid());
            added_fields := added_fields || (s.value ->> 'key');
        end if;
    end loop;

    -- Shared templates, after the ones the institution has; a shared template with the same name is kept.
    next_sort := coalesce((select max(sort_order) from public.message_templates where institution_id = inst and is_shared), 0);
    for s in select t.value from jsonb_array_elements(coalesce(pack.json -> 'templates', '[]')) with ordinality as t(value, ord)
             order by t.ord loop
        if not exists (select 1 from public.message_templates where institution_id = inst and is_shared
                       and lower(btrim(name)) = lower(btrim(s.value ->> 'name'))) then
            next_sort := next_sort + 1;
            insert into public.message_templates (institution_id, name, body, lang, channels, category, is_shared, owner_id, sort_order)
            values (inst, btrim(s.value ->> 'name'), s.value ->> 'body', 'bn', '{whatsapp,sms}', s.value ->> 'category', true, null,
                next_sort);
            added_templates := added_templates || btrim(s.value ->> 'name');
        end if;
    end loop;

    -- Starter rules as drafts (after the stages and templates above, so a starter can point at them).
    for s in select st from jsonb_array_elements(private.rule_starters(inst)) st
             where st ->> 'key' in (select e ->> 'starter' from jsonb_array_elements(coalesce(pack.json -> 'rules', '[]')) e) loop
        def := jsonb_build_object('name', s.st ->> 'name_bn', 'trigger', s.st -> 'trigger', 'conditions', s.st -> 'conditions',
            'actions', s.st -> 'actions', 'limits', s.st -> 'limits');
        insert into public.rules (institution_id, name, status, trigger, conditions, actions, limits, starter_key, created_by, updated_by)
        values (inst, def ->> 'name', 'draft', def -> 'trigger', def -> 'conditions', def -> 'actions', def -> 'limits',
            s.st ->> 'key', auth.uid(), auth.uid())
        returning * into rule;
        insert into public.rule_versions (rule_id, version, institution_id, def, saved_by) values (rule.id, 1, inst, def, auth.uid());
        added_rules := added_rules || (s.st ->> 'key');
    end loop;

    update public.institution_levels set pack_id = pack.pack_id, pack_version = pack.version, pack_applied_at = now()
    where id = lvl.id;
    perform private.config_version(inst, 'pack', p_level_key, null,
        jsonb_build_object('pack_id', pack.pack_id, 'version', pack.version, 'modules_added', added_modules,
                           'stages_added', added_stages, 'fields_added', added_fields, 'templates_added', added_templates,
                           'rules_added', added_rules));
    return plan || jsonb_build_object('modules_added', to_jsonb(added_modules),
        'stages_added', cardinality(added_stages), 'fields_added', cardinality(added_fields),
        'templates_added', cardinality(added_templates), 'rules_added', cardinality(added_rules), 'already_applied', false);
exception when others then
    if sqlstate in ('42501', 'P0002', '22023') then
        raise;
    end if;
    raise exception 'Could not set up your preset. Nothing was changed. Try again.' using errcode = 'P0001';
end
$$;

revoke execute on function private.pack_plan(uuid, public.config_packs) from public, anon, authenticated;
