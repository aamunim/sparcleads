-- D369: voice notes on a lead.
begin;
create extension if not exists pgtap with schema extensions;
select plan(31);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'), ('a0000000-0000-4000-8000-00000000000b', 'babul@test.invalid'),
    ('a0000000-0000-4000-8000-00000000000c', 'chitra@test.invalid'), ('a0000000-0000-4000-8000-00000000000d', 'dipu@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000b', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('22222222-2222-4222-8222-222222222222', 'a0000000-0000-4000-8000-00000000000d', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'a0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'a0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'a0000000-0000-4000-8000-00000000000d', '22222222-2222-4222-8222-222222222222');
insert into public.leads (id, institution_id, name, phone, stage_id, assigned_to)
select x.id::uuid, '11111111-1111-4111-8111-111111111111', x.name, x.phone,
    (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new'),
    'a0000000-0000-4000-8000-00000000000b'
from (values ('1ead0000-0000-4000-8000-000000000001', 'Rahim', '01300000001'), ('1ead0000-0000-4000-8000-000000000002', 'Rahim 2', '01300000002')) x (id, name, phone);

create function pg_temp.me(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
create function pg_temp.v(p integer) returns uuid language sql as $$ select ('b0000000-0000-4000-8000-00000000000' || p)::uuid $$;
create function pg_temp.lead(p integer) returns uuid language sql as $$ select ('1ead0000-0000-4000-8000-00000000000' || p)::uuid $$;
create function pg_temp.path(l integer, v integer) returns text language sql as $$
    select '11111111-1111-4111-8111-111111111111/' || pg_temp.lead(l) || '/' || pg_temp.v(v) || '.m4a' $$;
create function pg_temp.notes(p integer) returns jsonb language sql as $$ select public.lead_voice_notes(pg_temp.lead(p)) -> 'notes' $$;
create temp table k (name text primary key, id uuid);
grant all on k to authenticated;

set local role authenticated;
select pg_temp.me('b');
select is(public.lead_voice_notes(pg_temp.lead(1)) - 'folder' - 'transcripts', '{"can_record": true, "max_minutes": 10, "notes": []}'::jsonb, 'on from the start, 10 minutes');
select ok(public.lead_media_add_ok(pg_temp.path(1, 1)), 'the lead''s person may upload');
select ok(not public.lead_media_add_ok(replace(pg_temp.path(1, 1), '11111111-1111-4111-8111-111111111111', '22222222-2222-4222-8222-222222222222')), 'not into another institution');
select ok(not public.lead_media_add_ok(replace(pg_temp.path(1, 1), '.m4a', '.exe')), 'only a recording');
select ok(not public.lead_media_add_ok('11111111-1111-4111-8111-111111111111/../' || pg_temp.v(1) || '.m4a'), 'no odd folder');
select throws_ok($$ select public.voice_note_add(pg_temp.v(1), pg_temp.lead(1), 'call', 42, 5000) $$, 'P0002', 'The recording has not arrived yet.',
    'not before the audio is there');
-- from here every recording has arrived
reset role;
create or replace function private.media_uploaded(p_path text) returns boolean language sql stable set search_path = '' as $f$ select true $f$;
set local role authenticated;
select is(public.voice_note_add(pg_temp.v(1), pg_temp.lead(1), 'call', 42, 5000, now() - interval '2 hours') ->> 'id', pg_temp.v(1)::text, 'saved');
select is(public.voice_note_add(pg_temp.v(1), pg_temp.lead(1), 'call', 42, 5000) ->> 'id', pg_temp.v(1)::text, 'sent twice is fine');
select is(jsonb_array_length(pg_temp.notes(1)), 1, 'and is there once');
select is(pg_temp.notes(1) -> 0 ->> 'context', 'call', 'with where it was recorded');
select ok((pg_temp.notes(1) -> 0 ->> 'at')::timestamptz < now() - interval '1 hour', 'and when it was recorded');
insert into k select 'call', public.log_call(pg_temp.lead(1), 'connected');
insert into k select 'other', public.log_call(pg_temp.lead(2), 'connected');
select is(public.voice_notes_link(array[pg_temp.v(1)], (select id from k where name = 'other')), 0, 'not tied to a call with another lead');
select is(public.voice_notes_link(array[pg_temp.v(1)], (select id from k where name = 'call')), 1, 'tied to its call');
select is(pg_temp.notes(1) -> 0 ->> 'call_id', (select id::text from k where name = 'call'), 'and shown with it');
select lives_ok($$ select public.voice_note_add(pg_temp.v(2), pg_temp.lead(1), 'call', 5, 900, null, (select id from k where name = 'call')) $$, 'a late upload knows its call');
select throws_ok($$ select public.voice_note_add(pg_temp.v(3), pg_temp.lead(1), 'song', 5, 900) $$, '23514', null, 'an unknown place is refused');
select ok(public.lead_media_file_ok(pg_temp.path(1, 1)), 'it can be played');

select pg_temp.me('c');
select throws_ok($$ select public.lead_voice_notes(pg_temp.lead(1)) $$, 'P0002', null, 'somebody who does not see the lead gets nothing');
select ok(not public.lead_media_file_ok(pg_temp.path(1, 1)) and not public.lead_media_add_ok(pg_temp.path(1, 5)), 'neither the audio');
select throws_ok($$ select public.voice_note_delete(pg_temp.v(1)) $$, 'P0002', null, 'and cannot delete it');
select pg_temp.me('d');
select ok(not public.lead_media_file_ok(pg_temp.path(1, 1)), 'another institution neither');

select pg_temp.me('a');
select is(public.recent_contact(pg_temp.lead(1)) ->> 'kind', 'call', 'the call warns first');
select public.voice_note_delete(pg_temp.v(1));
select is(jsonb_array_length(pg_temp.notes(1)), 1, 'an admin deletes it');
select ok(not public.lead_media_file_ok(pg_temp.path(1, 1)), 'then it does not play');
select public.voice_note_delete(pg_temp.v(1), true);
select is(jsonb_array_length(pg_temp.notes(1)), 2, 'and brings it back');

-- merging
insert into k select 'merge', public.merge_leads(pg_temp.lead(2), array[pg_temp.lead(1)]);
select is(jsonb_array_length(pg_temp.notes(2)), 2, 'the recordings follow a merge');
select ok(public.lead_media_add_ok(pg_temp.path(1, 4)), 'a recording from before the merge may still arrive');
select public.voice_note_add(pg_temp.v(4), pg_temp.lead(1), 'note', 9, 900);
select is(jsonb_array_length(pg_temp.notes(2)), 3, 'and lands on the lead that stayed');
select public.unmerge_lead((select id from k where name = 'merge'));
select is(jsonb_array_length(pg_temp.notes(1)), 2, 'undoing the merge brings them back');

select public.set_setting('voice_notes', '{"on": false, "max_minutes": 5}', 0);
select is((public.lead_voice_notes(pg_temp.lead(1)) ->> 'can_record')::boolean, false, 'turned off: no recording, the old ones stay');
reset role;
delete from public.lead_media where id = pg_temp.v(1);
select ok(exists (select 1 from private.media_trash where storage_path = pg_temp.path(1, 1)), 'a removed row leaves its audio for the worker');
select * from finish();
rollback;
