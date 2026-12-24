-- Leads by the institution's own fields (D382): choices, yes / no, stars, numbers, days, filled and empty.
begin;
create extension if not exists pgtap with schema extensions;
select plan(19);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');


insert into public.custom_field_defs (institution_id, entity, key, type, label_en, label_bn, config) values
    ('11111111-1111-4111-8111-111111111111', 'lead', 'blood', 'dropdown', 'blood', 'blood', '{"options": [{"key": "a_pos", "label_en": "a_pos", "label_bn": "a_pos"}, {"key": "b_pos", "label_en": "b_pos", "label_bn": "b_pos"}]}'),
    ('11111111-1111-4111-8111-111111111111', 'lead', 'likes', 'multi_select', 'likes', 'likes', '{"options": [{"key": "art", "label_en": "art", "label_bn": "art"}, {"key": "chess", "label_en": "chess", "label_bn": "chess"}, {"key": "music", "label_en": "music", "label_bn": "music"}]}'),
    ('11111111-1111-4111-8111-111111111111', 'lead', 'hostel', 'yes_no', 'hostel', 'hostel', '{}'),
    ('11111111-1111-4111-8111-111111111111', 'lead', 'gpa', 'decimal', 'gpa', 'gpa', '{}'),
    ('11111111-1111-4111-8111-111111111111', 'lead', 'born', 'date', 'born', 'born', '{}'),
    ('11111111-1111-4111-8111-111111111111', 'lead', 'stars', 'rating', 'stars', 'stars', '{}'),
    ('11111111-1111-4111-8111-111111111111', 'lead', 'note', 'text', 'note', 'note', '{}');
insert into public.leads (id, institution_id, name, phone, stage_id, custom)
select v.id::uuid, '11111111-1111-4111-8111-111111111111', v.name, v.phone, s.id, v.custom::jsonb
from (values
    ('1e000000-0000-4000-8000-000000000001', 'Asha', '01300007141', '{"blood": "a_pos", "likes": ["art", "chess"], "hostel": true, "gpa": 4.5, "born": "2008-03-01", "stars": 4}'),
    ('1e000000-0000-4000-8000-000000000002', 'Bilal', '01300007142', '{"blood": "b_pos", "likes": ["chess"], "hostel": false, "gpa": 3, "born": "2009-07-15", "note": "x"}'),
    ('1e000000-0000-4000-8000-000000000003', 'Chaity', '01300007143', '{}')) v(id, name, phone, custom)
join public.pipeline_stages s on s.institution_id = '11111111-1111-4111-8111-111111111111' and s.key = 'new';

select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;

create function pg_temp.names(p jsonb) returns text language sql as $$
    select string_agg(r ->> 'name', ', ' order by r ->> 'name') from jsonb_array_elements(public.leads_list(p) -> 'rows') r
$$;

create function pg_temp.f(f jsonb) returns text language sql as $$
    select coalesce(pg_temp.names(jsonb_build_object('fields', f)), '')
$$;

select is(pg_temp.f('{"blood": ["a_pos"]}'), 'Asha', 'one choice');
select is(pg_temp.f('{"blood": ["a_pos", "b_pos"]}'), 'Asha, Bilal', 'either of two choices');
select is(pg_temp.f('{"likes": ["chess"]}'), 'Asha, Bilal', 'a many-choice field: one in common');
select is(pg_temp.f('{"likes": ["art", "music"]}'), 'Asha', 'a many-choice field: only who has it');
select is(pg_temp.f('{"hostel": ["true"]}'), 'Asha', 'yes');
select is(pg_temp.f('{"hostel": ["false"]}'), 'Bilal', 'no is an answer, empty is not');
select is(pg_temp.f('{"stars": ["4", "5"]}'), 'Asha', 'stars');
select is(pg_temp.f('{"blood": ["-"]}'), 'Chaity', 'left empty');
select is(pg_temp.f('{"likes": ["-", "art"]}'), 'Asha, Chaity', 'empty or a choice');
select is(pg_temp.f('{"note": ["*"]}'), 'Bilal', 'filled in');
select is(pg_temp.f('{"gpa": {"min": 4}}'), 'Asha', 'at least');
select is(pg_temp.f('{"gpa": {"min": 2, "max": 4}}'), 'Bilal', 'between two numbers');
select is(pg_temp.f('{"born": {"from": "2009-01-01", "to": "2009-12-31"}}'), 'Bilal', 'between two days');
select is(pg_temp.f('{"blood": ["a_pos"], "hostel": ["false"]}'), '', 'every field has to fit');
select is(pg_temp.f('{"blood": [], "gpa": {"min": "a"}, "born": "x"}'), 'Asha, Bilal, Chaity', 'a pick that is none is no filter');
select is(pg_temp.names('{"fields": ["blood"]}'), 'Asha, Bilal, Chaity', 'something else than picks is no filter');
select ok(not public.own_fields_match('{"gpa": "five"}', '{"gpa": {"min": 1}}') and public.own_fields_match('{"blood": "", "likes": []}', '{"blood": ["-"], "likes": ["-"]}'),
    'a word is not a number, and nothing typed is empty');
select is(public.lead_filter_settings() #>> '{value,fields,-1,key}', 'own_fields', 'the settings offer them, last');
select lives_ok($$select public.lead_filters_save(jsonb_build_object('fields', jsonb_build_array(jsonb_build_object('key', 'own_fields', 'enabled', false))), 0)$$,
    'and they can be switched off');

select * from finish();
rollback;
