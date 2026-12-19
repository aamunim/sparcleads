-- Help centre, tours and practice mode (spec §1.32).
begin;
create extension if not exists pgtap with schema extensions;
select plan(20);

insert into auth.users (id, email) values
    ('0a000000-0000-4000-8000-00000000000b', 'omar@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('f0000000-0000-4000-8000-00000000000f', 'platform@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', '0a000000-0000-4000-8000-00000000000b', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000b', '0a000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
insert into public.platform_admins (user_id, role) values ('f0000000-0000-4000-8000-00000000000f', 'owner');
insert into public.custom_field_defs (institution_id, entity, key, type, label_en, label_bn)
values ('11111111-1111-4111-8111-111111111111', 'lead', 'ssc_gpa', 'decimal', 'SSC GPA', 'এসএসসি জিপিএ');

-- The platform writes help
select set_config('request.jwt.claims',
    '{"sub": "f0000000-0000-4000-8000-00000000000f", "session_id": "5e550000-0000-4000-8000-0000000000ff", "role": "authenticated", "aal": "aal2"}', true);
set local role authenticated;
select throws_ok($$select public.platform_help_save('article', '{"key": "import-leads", "title_en": "Import", "title_bn": "ইমপোর্ট",
    "category": "leads", "status": "published", "body_en": "How"}')$$, '22023', null, 'publishing needs both languages');
select lives_ok($$select public.platform_help_save('article', '{"key": "import-leads", "title_en": "Import", "title_bn": "ইমপোর্ট",
    "category": "leads", "status": "published", "body_en": "How", "body_bn": "কীভাবে"}')$$, 'an article is published');
select lives_ok($$select public.platform_help_save('article', '{"key": "admin-only", "title_en": "Admin", "title_bn": "অ্যাডমিন",
    "category": "settings", "status": "published", "body_en": "x", "body_bn": "x", "roles": ["admin"]}')$$, 'an admin-only article');
select lives_ok($$select public.platform_help_save('tour', '{"key": "caller", "roles": ["caller"], "steps": [
    {"anchor": "leads", "title_en": "Your leads", "title_bn": "আপনার লিড", "body_en": "All your leads.", "body_bn": "সব লিড।"},
    {"anchor": "call", "title_en": "Call", "title_bn": "কল", "body_en": "Tap to call.", "body_bn": "কল করুন।"},
    {"anchor": "fees", "title_en": "Fees", "title_bn": "ফি", "body_en": "Fees.", "body_bn": "ফি।", "module": "online_payment"}]}')$$,
    'a tour is saved');
reset role;
select is((select version from public.help_tours where key = 'caller'), 1, 'version 1');
create temp table tour_row as select to_jsonb(t) as r from public.help_tours t where key = 'caller';
grant select on tour_row to authenticated;
set local role authenticated;
select lives_ok($$select public.platform_help_save('tour', (select r from tour_row))$$, 'saved again');
reset role;
select is((select version from public.help_tours where key = 'caller'), 2, 'saving bumps the version, so it shows again');
set local role authenticated;

-- A counsellor's bundle
select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal1"}', true);
select throws_ok($$select public.platform_help_save('tip', '{}')$$, '42501', null, 'members cannot edit platform help');
select is((select count(*)::int from jsonb_array_elements((public.help_bundle(100)) -> 'articles') a
           where a ->> 'key' in ('import-leads', 'admin-only')), 1, 'a counsellor gets the articles for their role');
select is((select jsonb_array_length(t -> 'steps') from jsonb_array_elements((public.help_bundle(100)) -> 'tours') t
           where t ->> 'key' = 'caller'), 2, 'a step for a module that is off is left out');
select lives_ok($$select public.mark_tour_seen('caller', 2)$$, 'the tour is marked seen');
select is((public.help_bundle(100)) -> 'seen', '["tour:caller:2"]'::jsonb, 'and listed as seen');
select lives_ok($$select public.help_vote('import-leads', false, 'Too short')$$, 'a 👎 with a comment');
select throws_ok($$select public.help_note_save(null, '{"title_en": "Fees", "title_bn": "ফি"}')$$, '42501', null,
    'only help.manage writes institution notes');

-- Practice
create temp table space as select public.practice_enter() as id;
select ok((select id from space) is not null, 'practice starts');
select is(public.practice_enter(), (select id from space), 'entering again returns the same space');
reset role;
select is((select count(*)::int from public.institutions where practice_of = '11111111-1111-4111-8111-111111111111'), 1,
    'one practice space, linked to the live institution');
select is((select count(*)::int from public.custom_field_defs d join public.institutions i on i.id = d.institution_id
           where i.practice_of is not null), 1, 'the configuration is copied');
select set_config('request.jwt.claims', '', true);
update public.memberships set status = 'deactivated'
where institution_id = '11111111-1111-4111-8111-111111111111' and user_id = 'c0000000-0000-4000-8000-00000000000c';
select is((select m.status from public.memberships m join public.institutions i on i.id = m.institution_id
           where i.practice_of is not null and m.user_id = 'c0000000-0000-4000-8000-00000000000c'), 'removed',
    'the practice membership ends with the live one');
update public.institutions set last_used_at = now() - interval '91 days' where practice_of is not null;
select is(private.practice_cleanup(), 1, 'an idle space is deleted after 90 days');

select * from finish();
rollback;
