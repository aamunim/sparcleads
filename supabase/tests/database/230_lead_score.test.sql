-- Lead score, the admission chance (spec §2.17).
begin;
create extension if not exists pgtap with schema extensions;
select plan(11);

insert into auth.users (id, email) values ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
insert into public.lead_sources (id, institution_id, name) values
    ('5c000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'বন্ধুর সুপারিশ');
create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
insert into k select key, id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111';
insert into k select 'reason', id from public.lost_reasons where name = 'Fee too high';
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;

select is((select counts_as_interested from public.pipeline_stages where id = pg_temp.s('interested')), true, 'seeded stage flags');
select is((select is_referral from public.lead_sources where id = '5c000000-0000-4000-8000-000000000001'), false,
    'a Bangla referral source is not guessed');

select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01711000001"}'));
select is((select score from public.leads where id = pg_temp.s('l1')), 30, 'a new lead starts at the base');

select public.log_call(pg_temp.s('l1'), 'connected', null, 60);
select is((select score from public.leads where id = pg_temp.s('l1')), 45, 'an answered call adds 15');
select public.update_lead(pg_temp.s('l1'), '{"rating": "hot"}', (select version from public.leads where id = pg_temp.s('l1')));
select is((select score from public.leads where id = pg_temp.s('l1')), 55, 'hot adds 10');
select public.finish_visit(pg_temp.s('l1'), 'visited');
select is((select score from public.leads where id = pg_temp.s('l1')), 90, 'a visit (+25) and Interested (+10)');
select ok((select score_reasons @> '[{"key": "visited", "points": 25}]' from public.leads where id = pg_temp.s('l1')), 'with the reasons');

reset role;
update public.lead_sources set is_referral = true where id = '5c000000-0000-4000-8000-000000000001';
select set_config('app.lead_system_write', 'on', true);
update public.leads set source_id = '5c000000-0000-4000-8000-000000000001' where id = pg_temp.s('l1');
select set_config('app.lead_system_write', 'off', true);
select is((select score from public.leads where id = pg_temp.s('l1')), 100, 'a flagged referral source adds 10, capped at 100');
select is(private.refresh_lead_scores(array[pg_temp.s('l1')]), 0, 'nothing changed, nothing written');

set local role authenticated;
select public.mark_lost(pg_temp.s('l1'), pg_temp.s('reason'), 'Too costly');
select is((select score from public.leads where id = pg_temp.s('l1')), 0, 'Not Now scores 0');
select throws_ok($$select public.recalc_lead_scores()$$, '42501', null, 'only admins recalculate');

select * from finish();
rollback;
