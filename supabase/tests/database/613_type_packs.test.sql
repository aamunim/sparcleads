-- Institution types and presets (D225): the new packs, a preview before the level exists, stages added in place,
-- add-only and idempotent, two levels sharing one pipeline, owner only.
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bina@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true)
$$;

select is((select count(distinct pack_id)::int from public.config_packs where pack_id in ('kg', 'school', 'college', 'polytechnic')), 4,
    'the four new packs are published');

select pg_temp.as_user('a');
set local role authenticated;

select is((public.apply_pack(null, 'school', true)) ->> 'stages_added', '4', 'a preview works before any level exists');
select is((select count(*)::int from jsonb_array_elements(public.apply_pack(null, 'school', true) -> 'stages') s
           where (s ->> 'exists')::boolean), 4, 'it marks the stages the institution already has');
select throws_ok($$select public.apply_pack(null, 'school', false)$$, '22023', null, 'applying needs a level');
select throws_ok($$select public.apply_pack('nowhere', 'school', true)$$, '22023', null, 'an unknown level is refused');

select lives_ok($$select public.onboarding_save_step('types', '{"levels": [
    {"key": "high_school", "type": "high_school", "name": "Secondary", "pack_id": "school"},
    {"key": "college", "type": "college", "name": "Higher secondary", "pack_id": "college"}]}')$$,
    'two levels are saved with their packs');
select is((select string_agg(key || ':' || pack_id, ',' order by sort) from public.institution_levels),
    'high_school:school,college:college', 'each level records its pack');
select is((select string_agg(key, ',' order by sort_order) from public.pipeline_stages where kind = 'open'),
    'new,contacted,board_applied,nominated,migration,form_bought,form_submitted,test_lottery,selected,interested,campus_visit,follow_up,papers_pending,ready',
    'new stages sit after the pack stage before them, and both packs share one pipeline');
select is((select count(*)::int from public.pipeline_stages where kind = 'won'), 1, 'there is still one won stage');
select ok((select enabled from public.institution_modules where module_key = 'lottery'), 'the pack switches its modules on');

select is((public.apply_pack('high_school', 'school', false)) ->> 'already_applied', 'true', 'applying again changes nothing');
select is((select count(*)::int from public.pipeline_stages), 17, 'and adds no stage twice');

reset role;
update public.pipeline_stages set name = 'Form sold' where key = 'form_bought';
select pg_temp.as_user('a');
set local role authenticated;
select is((select name from public.pipeline_stages where key = 'form_bought'), 'Form sold', 'a renamed stage keeps its name');

select pg_temp.as_user('b');
select throws_ok($$select public.apply_pack('college', 'college', true)$$, '42501', null, 'only the owner applies packs');

select * from finish();
rollback;
