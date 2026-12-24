-- D377: more places for voice notes, a note for a lead just given away, and what the AI gets.
begin;
create extension if not exists pgtap with schema extensions;
select plan(17);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'), ('a0000000-0000-4000-8000-00000000000b', 'babul@test.invalid'),
    ('a0000000-0000-4000-8000-00000000000c', 'chitra@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.institution_modules (institution_id, module_key, enabled) values
    ('11111111-1111-4111-8111-111111111111', 'ai', true), ('11111111-1111-4111-8111-111111111111', 'voice_notes', true);
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000b', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id)
select ('5e550000-0000-4000-8000-00000000000' || x)::uuid, ('a0000000-0000-4000-8000-00000000000' || x)::uuid, '11111111-1111-4111-8111-111111111111'
from unnest(array['a', 'b', 'c']) x;
insert into public.leads (id, institution_id, name, phone, stage_id, assigned_to)
select x.id::uuid, '11111111-1111-4111-8111-111111111111', x.name, x.phone,
    (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new'),
    'a0000000-0000-4000-8000-00000000000b'
from (values ('1ead0000-0000-4000-8000-000000000001', 'Rahim', '01300000001'), ('1ead0000-0000-4000-8000-000000000002', 'Karim', '01300000002')) x (id, name, phone);
create or replace function private.media_uploaded(p_path text) returns boolean language sql stable set search_path = '' as $f$ select true $f$;
create function pg_temp.me(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
create function pg_temp.v(p integer) returns uuid language sql as $$ select ('b0000000-0000-4000-8000-00000000000' || p)::uuid $$;
create function pg_temp.lead(p integer) returns uuid language sql as $$ select ('1ead0000-0000-4000-8000-00000000000' || p)::uuid $$;
create function pg_temp.path(l integer, v integer) returns text language sql as $$
    select '11111111-1111-4111-8111-111111111111/' || pg_temp.lead(l) || '/' || pg_temp.v(v) || '.m4a' $$;

set local role authenticated;
select pg_temp.me('b');
select lives_ok($$ select public.voice_note_add(pg_temp.v(1), pg_temp.lead(1), 'payment', 30, 5000) $$, 'recorded with a payment');
select lives_ok($$ select public.voice_note_add(pg_temp.v(2), pg_temp.lead(1), 'discount', 30, 5000) $$, 'and with a discount');
select throws_ok($$ select public.voice_note_add(pg_temp.v(3), pg_temp.lead(1), 'party', 30, 5000) $$, '23514', null, 'an unknown place is refused');
-- given away: what was recorded for it still arrives
select is((public.hand_over_leads(array[pg_temp.lead(1)], 'a0000000-0000-4000-8000-00000000000c') ->> 'done')::int, 1, 'the lead is given to Chitra');
reset role;
select is((select public.lead_visible(institution_id, assigned_to, created_by, course_ids, deleted_at, merged_into, banked_at, branch_id) from public.leads
           where id = pg_temp.lead(1)), false, 'Babul no longer sees it');
set local role authenticated;
select ok(public.lead_media_add_ok(pg_temp.path(1, 4)), 'Babul may still upload');
select lives_ok($$ select public.voice_note_add(pg_temp.v(4), pg_temp.lead(1), 'handover', 20, 5000) $$, 'and the note is added');
select ok(not public.lead_media_file_ok(pg_temp.path(1, 4)), 'but Babul cannot listen to that lead');
select ok(not public.lead_media_add_ok(replace(pg_temp.path(1, 4), '/b0', '/files/b0')), 'files do not get this exception');
select pg_temp.me('c');
select ok(public.lead_media_file_ok(pg_temp.path(1, 4)), 'Chitra can listen');
select ok(public.lead_media_add_ok(pg_temp.path(2, 5)) is false, 'a lead that was never Chitra''s stays closed');
reset role;
update public.lead_activity set created_at = now() - interval '8 days' where lead_id = pg_temp.lead(1);
select pg_temp.me('b');
select ok(not public.lead_media_add_ok(pg_temp.path(1, 6)), 'after a week it is closed');

-- the text reaches the AI, with numbers hidden
delete from public.lead_chances;
select public.media_worker_done(pg_temp.v(1), 'Father will pay on Sunday, call 01712345678', '[]', 30);
select is((select e ->> 'text' from jsonb_array_elements(private.ai_chance_input(pg_temp.lead(1)) -> 'events') e where e ->> 'kind' = 'voice_note'),
          'Father will pay on Sunday, call [phone]', 'the lead chance reads it');
select is((select count(*)::int from public.lead_chances where lead_id = pg_temp.lead(1)), 1, 'and looks at the lead again');
select ok(private.ai_chance_changed(pg_temp.lead(1), now() - interval '1 minute'), 'the lead counts as changed');
select private.sup_notes_collect('11111111-1111-4111-8111-111111111111');
select is((select count(*)::int from public.note_insights where source = 'voice'), 1, 'the supervisor collects it');
update public.note_insights set status = 'done' where source <> 'voice';
select is(private.sup_notes_todo('11111111-1111-4111-8111-111111111111', gen_random_uuid()) -> 'notes' -> 0 ->> 'text',
          'Father will pay on Sunday, call [phone]', 'and reads it, masked');

select * from finish();
rollback;
