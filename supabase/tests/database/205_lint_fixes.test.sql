-- Regression: adding a stage from the app, and reopening a lead to a chosen stage.
begin;
create extension if not exists pgtap with schema extensions;
select plan(4);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
insert into k select key, id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111';
insert into k select 'reason_fee', id from public.lost_reasons where name = 'Fee too high';
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;

select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
select ok(public.lookup_save('pipeline_stages', null, '{"name": "Docs sent", "kind": "open"}') is not null, 'an admin adds a stage');
select is((select key like 's\_%' from public.pipeline_stages where name = 'Docs sent'), true, 'it gets a key');

insert into k values ('lead', public.create_lead('{"name": "Rahim", "phone": "01711000001"}'));
select public.mark_lost(pg_temp.s('lead'), pg_temp.s('reason_fee'));
select lives_ok($$select public.reopen_lead(pg_temp.s('lead'), pg_temp.s('contacted'))$$, 'reopens to a chosen stage');
select is((select stage_id from public.leads where id = pg_temp.s('lead')), pg_temp.s('contacted'), 'and lands there');

select * from finish();
rollback;
