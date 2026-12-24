-- Settings → Leads, second part (D235): lead_cards and lead_filters settings, the filter list
-- clean-up, and the list design for everyone.
begin;
create extension if not exists pgtap with schema extensions;
select plan(13);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
insert into public.saved_filters (institution_id, owner_id, name, filters, is_shared) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'Hot this week', '{}', true),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'Mine only', '{}', false);
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true)
$$;

create temp table r (name text primary key, v jsonb);
grant all on r to authenticated;
set local role authenticated;

-- lead cards: a plain setting
select pg_temp.as_user('a');
select is((select public.get_settings() -> 'lead_cards' -> 'value'), '{"stale_days": 7, "papers_from": "auto"}'::jsonb,
    'lead cards start at 7 days and Auto');
select throws_ok($$select public.set_setting('lead_cards', '{"stale_days": 4, "papers_from": "auto"}', 0)$$,
    '22023', null, 'a day count outside the choices is refused');
select lives_ok($$select public.set_setting('lead_cards',
        '{"stale_days": 0, "papers_from": "0b000000-0000-4000-8000-000000000001"}', 0)$$,
    'off and a stage id are accepted');

-- lead filters
select pg_temp.as_user('c');
insert into r values ('c', public.lead_filter_settings());
select is((select (v ->> 'can_edit')::boolean from r where name = 'c'), false, 'a counsellor sees the list but cannot change it');
select is((select jsonb_array_length(v -> 'shared') from r where name = 'c'), 1, 'only shared filters are listed');
select throws_ok($$select public.lead_filters_save('{"fields": []}', 0)$$, '42501', null, 'a counsellor cannot save');

select pg_temp.as_user('a');
insert into r values ('a', public.lead_filter_settings());
select is((select jsonb_array_length(v -> 'value' -> 'fields') from r where name = 'a'), 23, 'all twenty-three filters are listed');
select is((select v -> 'value' -> 'fields' -> 11 from r where name = 'a'), '{"key": "campaign", "enabled": false}'::jsonb,
    'Campaign starts switched off');
select throws_ok($$select public.lead_filters_save((select jsonb_build_object('fields', jsonb_agg(f || '{"enabled": false}'))
        from jsonb_array_elements((select v -> 'value' -> 'fields' from r where name = 'a')) f), 0)$$,
    '22023', 'Keep at least one filter switched on.', 'switching every filter off is refused');

insert into r values ('saved', public.lead_filters_save(
    '{"fields": [{"key": "stage", "enabled": true}, {"key": "nonsense", "enabled": true}, {"key": "stage", "enabled": false},
                 {"key": "rating", "enabled": false}]}', 0));
select is((select v -> 'value' -> 'fields' -> 0 from r where name = 'saved'), '{"key": "stage", "enabled": true}'::jsonb,
    'a key given twice keeps its first state');
select is((select jsonb_path_query_array(v -> 'value' -> 'fields', '$[0 to 2].key') from r where name = 'saved'),
    '["stage", "rating", "next_call"]'::jsonb, 'unknown keys are dropped, a repeated key kept once, missing ones appended');

-- list design for everyone
select throws_ok($$select public.set_list_design_all('fancy')$$, '22023', 'Choose New or Classic.', 'an unknown design is refused');
select is(public.set_list_design_all('classic'), 2, 'both members get the classic design');

select * from finish();
rollback;
