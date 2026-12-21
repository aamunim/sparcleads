-- The console's help editor (D292): the platform lists every article, tip and tour with the feedback counts;
-- nobody else can.
begin;
create extension if not exists pgtap with schema extensions;
select plan(7);

insert into auth.users (id, email) values
    ('0a000000-0000-4000-8000-00000000000b', 'omar@test.invalid'),
    ('f0000000-0000-4000-8000-00000000000f', 'platform@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', '0a000000-0000-4000-8000-00000000000b', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000b', '0a000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111');
insert into public.platform_admins (user_id, role) values ('f0000000-0000-4000-8000-00000000000f', 'owner');

insert into public.help_articles (key, title_en, title_bn, body_en, body_bn, category, status) values
    ('zz-draft-one', 'Draft', 'খসড়া', '', '', 'leads', 'draft');
insert into public.help_feedback (institution_id, article_key, user_id, helpful, comment) values
    ('11111111-1111-4111-8111-111111111111', 'zz-draft-one', '0a000000-0000-4000-8000-00000000000b', false, 'Too short');

select set_config('request.jwt.claims',
    '{"sub": "f0000000-0000-4000-8000-00000000000f", "session_id": "5e550000-0000-4000-8000-0000000000ff", "role": "authenticated", "aal": "aal2"}', true);
set local role authenticated;

select is((select a ->> 'status' from jsonb_array_elements(public.platform_help_list() -> 'articles') a where a ->> 'key' = 'zz-draft-one'), 'draft',
    'drafts are listed too');
select is((select (a ->> 'down')::int from jsonb_array_elements(public.platform_help_list() -> 'articles') a where a ->> 'key' = 'zz-draft-one'), 1,
    'with the 👎 count');
select ok((select jsonb_typeof(j -> 'tips') = 'array' and jsonb_typeof(j -> 'tours') = 'array' from (select public.platform_help_list() as j) x), 'tips and tours come along');
select ok(jsonb_array_length(public.platform_help_list() -> 'modules') > 0, 'and the modules to choose from');
select lives_ok($$select public.platform_help_save('article', '{"key": "zz-draft-one", "title_en": "Draft", "title_bn": "খসড়া",
    "category": "leads", "status": "published", "body_en": "Now", "body_bn": "এখন"}')$$, 'the editor publishes it');
select is((select a ->> 'version' from jsonb_array_elements(public.platform_help_list() -> 'articles') a where a ->> 'key' = 'zz-draft-one'),
    '2', 'saving bumps the version');

select set_config('request.jwt.claims',
    '{"sub": "0a000000-0000-4000-8000-00000000000b", "session_id": "5e550000-0000-4000-8000-00000000000b", "role": "authenticated", "aal": "aal1"}', true);
select throws_ok($$select public.platform_help_list()$$, '42501', null, 'an institution owner cannot list help content');

select * from finish();
rollback;
