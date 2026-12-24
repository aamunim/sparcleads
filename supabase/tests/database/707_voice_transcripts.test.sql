-- D370: transcripts of voice notes, minutes and removing audio.
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
insert into public.leads (id, institution_id, name, phone, stage_id)
select x.id::uuid, '11111111-1111-4111-8111-111111111111', x.name, x.phone,
    (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new')
from (values ('1ead0000-0000-4000-8000-000000000001', 'Rahim', '01300000001'), ('1ead0000-0000-4000-8000-000000000002', 'Karim', '01300000002')) x (id, name, phone);
create function pg_temp.v(p integer) returns uuid language sql as $$ select ('b0000000-0000-4000-8000-00000000000' || p)::uuid $$;
create function pg_temp.status(p integer) returns text language sql security definer as $$ select transcript_status from public.lead_media where id = pg_temp.v(p) $$;
create function pg_temp.add(p integer, p_sec integer) returns void language sql security definer as $$
    insert into public.lead_media (id, institution_id, lead_id, storage_path, size_bytes, duration_sec, uploaded_by)
    values (pg_temp.v(p), '11111111-1111-4111-8111-111111111111', '1ead0000-0000-4000-8000-000000000001', 'x/' || p, 10, p_sec,
        'a0000000-0000-4000-8000-00000000000a') $$;
create function pg_temp.due() returns void language sql as $$ update public.lead_media set transcript_next = now() $$;
create function pg_temp.module(p boolean) returns void language sql as $$
    insert into public.institution_modules (institution_id, module_key, enabled) values ('11111111-1111-4111-8111-111111111111', 'voice_notes', p)
    on conflict (institution_id, module_key) do update set enabled = p $$;
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-4000-8000-00000000000a',
    'session_id', '5e550000-0000-4000-8000-00000000000a', 'role', 'authenticated', 'aal', 'aal1')::text, true);

select pg_temp.add(1, 30);
select is(pg_temp.status(1), 'off', 'module off: no transcript');
select pg_temp.module(true);
select pg_temp.add(2, 90);
select is(pg_temp.status(2), 'pending', 'module on: it waits for one');
select is((public.lead_voice_notes('1ead0000-0000-4000-8000-000000000001') ->> 'transcripts')::boolean, false, 'the platform has no key yet');
select is(public.media_worker_claim(false) -> 'notes', '[]'::jsonb, 'without a key nothing is taken');
select is(public.media_worker_claim(true) -> 'notes' -> 0 ->> 'id', pg_temp.v(2)::text, 'with a key it is');
select is(jsonb_array_length(public.media_worker_claim(true) -> 'notes'), 0, 'and not twice at once');
select public.media_worker_done(pg_temp.v(2), null, p_error => 'busy');
select is(pg_temp.status(2), 'pending', 'one failure: again later');
select pg_temp.due();
select public.media_worker_done(pg_temp.v(2), 'বাবার সাথে কথা বলে জানাবে', '[{"s": 0.4, "e": 2.1, "t": "বাবার সাথে কথা বলে জানাবে"}]', 91);
select is(pg_temp.status(2), 'done', 'the text arrived');
select is(private.plan_usage('11111111-1111-4111-8111-111111111111', 'voice_month'), 2, 'two minutes are counted');
-- by id: both notes of this test have the same time
select is((select n #>> '{segments,0,t}' from jsonb_array_elements(public.lead_voice_notes('1ead0000-0000-4000-8000-000000000001') -> 'notes') n where n ->> 'id' = pg_temp.v(2)::text), 'বাবার সাথে কথা বলে জানাবে', 'the page gets the lines');
select ok((public.lead_voice_notes('1ead0000-0000-4000-8000-000000000001') ->> 'transcripts')::boolean, 'and knows transcripts work');
select is(public.leads_list('{"q": "বাবার সাথে", "notes_too": true}') #>> '{rows,0,name}', 'Rahim', 'searching notes finds what was said');
select is(jsonb_array_length(public.leads_list('{"q": "বাবার সাথে"}') -> 'rows'), 0, 'only with "Notes too"');

select lives_ok(format('select public.voice_transcript_retry(%L)', pg_temp.v(1)), 'an older one can be asked for');
select is(pg_temp.status(1), 'pending', 'and waits');
select public.media_worker_claim(true);
select pg_temp.due();
select public.media_worker_claim(true);
select pg_temp.due();
select public.media_worker_claim(true);
select public.media_worker_done(pg_temp.v(1), null, p_error => 'bad audio');
select is(pg_temp.status(1), 'failed', 'three tries, then it failed');

select pg_temp.add(3, 120);
update private.voice_seconds set seconds = 299 * 60;
select pg_temp.due();
select is(jsonb_array_length(public.media_worker_claim(true) -> 'notes'), 0, 'over the month''s minutes it is not sent');
select is(pg_temp.status(3), 'limit', 'and says why');

select is(jsonb_array_length(public.media_worker_claim(false) -> 'trash'), 0, 'no audio to remove');
update public.lead_media set deleted_at = now() - interval '31 days' where id = pg_temp.v(2);
update public.lead_media set deleted_at = now() - interval '5 days' where id = pg_temp.v(1);
select is(private.media_purge(), 1, 'after 30 days a deleted one goes');
select is(public.media_worker_claim(false) -> 'trash', '["x/2"]'::jsonb, 'and its audio');
select public.media_worker_trashed(array['x/2']);
select is((select count(*)::int from private.media_trash), 0, 'once');
select is(private.plan_usage('11111111-1111-4111-8111-111111111111', 'voice_month'), 299, 'the minutes stay counted');
select pg_temp.module(false);
set local role authenticated;
select throws_ok($$ select public.media_worker_claim(true) $$, '42501', null, 'only the worker claims');
select * from finish();
rollback;
