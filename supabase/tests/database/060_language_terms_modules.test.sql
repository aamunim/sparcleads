-- Language, terminology, modules, branding, app versions (spec §1.13, §1.14, §1.19, §1.31).
begin;
create extension if not exists pgtap with schema extensions;
select plan(28);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('0a000000-0000-4000-8000-00000000000b', 'omar@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', '0a000000-0000-4000-8000-00000000000b', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('22222222-2222-4222-8222-222222222222', 'a0000000-0000-4000-8000-00000000000a', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
update public.app_settings set value = '{"start": "00:00", "end": "00:00"}' where key = 'quiet_hours';
insert into public.app_settings (institution_id, key, value) values
    ('11111111-1111-4111-8111-111111111111', 'quiet_hours', '{"start": "00:00", "end": "00:00"}')
    on conflict do nothing;

select ok((select 'config.branding' = any (permissions) from public.roles
    where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'admin'),
    'new institutions give Admins the branding, words, modules and language rights');

-- Asha, Admin of One
select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated"}', true);
set local role authenticated;

-- Language (per person)
select lives_ok($$select public.set_my_language('en', 'en', 'short_en')$$, 'a person sets their own language');
select is((select ui_language from public.profiles where id = 'a0000000-0000-4000-8000-00000000000a'), 'en', 'it is saved on the profile');
select throws_ok($$select public.set_my_language('fr')$$, '23514', null, 'only bn and en exist');

-- Terminology
select is(public.get_terms() -> 'term.lead' ->> 'en', 'Lead', 'built-in words come first');
select is(public.set_terms('[{"key": "term.lead", "en": "Prospect", "bn": "আগ্রহী"}]'), 1, 'an Admin overrides a word');
select is(public.get_terms() -> 'term.lead' ->> 'en', 'Prospect', 'the override is used');
select is((public.get_terms() -> 'term.lead' ->> 'overridden')::boolean, true, 'and marked as overridden');
select throws_ok($$select public.set_terms('[{"key": "term.unknown", "en": "X"}]')$$, '22023', null, 'unknown words are refused');
select throws_ok(format($$select public.set_terms('[{"key": "term.lead", "en": "%s"}]')$$, repeat('x', 61)), '22023', null,
    'labels are at most 60 characters');
select is(public.reset_terms(array['term.lead']), 1, 'reset to built-in');
select is(public.get_terms() -> 'term.lead' ->> 'en', 'Lead', 'the built-in word is back');
select ok((select count(*) from public.config_versions where config_kind = 'terminology') >= 2, 'each change writes a config version');

-- Modules
select ok(public.module_on('leads'), 'core modules are always on');
select ok(public.module_on('fees'), 'fees are on by default');
select ok(not public.module_on('branches'), 'branches are off by default');
select throws_ok($$select public.set_module('leads', false)$$, '22023', null, 'a core module cannot be turned off');
select throws_ok($$select public.set_module('supervisor', true)$$, '22023', null, 'Supervisor needs AI first');
select lives_ok($$select public.set_module('ai', true)$$, 'turn on AI');
select lives_ok($$select public.set_module('supervisor', true)$$, 'then Supervisor');
select throws_ok($$select public.set_module('ai', false)$$, '22023', null, 'AI cannot go off while Supervisor needs it');
select throws_ok($$select public.set_module('web_console', true)$$, '42501', null, 'the web console needs the platform to enable it');

-- Notices of a module that is off are not sent; texts follow the person's language
reset role;
select is(private.notify('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a',
    'missed_call', 'Missed call', ''), null::uuid, 'a notice of a module that is off is not sent');
select isnt(private.notify_i18n('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'assigned',
    '{"en": {"title": "Lead given to you"}, "bn": {"title": "আপনাকে লিড দেওয়া হয়েছে"}}', '{}', 'i18n:1'), null::uuid,
    'a bilingual notice is created');
select is((select title from public.notifications where dedupe = 'i18n:1'),
    'Test One: Lead given to you', 'it uses the person''s language');

-- Branding and the public calls
set local role anon;
select is(public.app_brand('11111111-1111-4111-8111-111111111111') ->> 'name', 'Test One', 'the login brand is public');
select ok(not (public.app_brand('11111111-1111-4111-8111-111111111111') ? 'web_title'), 'only the cleaned subset is public');
select is((public.app_version_policy() ->> 'min_supported_version_code')::int, 1, 'the version policy is public');

select * from finish();
rollback;
