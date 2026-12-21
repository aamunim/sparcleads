-- Days in the stage on the board (D297): leads_list gives stage_since and filters by stuck_days.
begin;
create extension if not exists pgtap with schema extensions;
select plan(5);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
select set_config('request.jwt.claims', '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
insert into k values ('l1', public.create_lead('{"name": "Ayaan", "phone": "01300000091"}', '{}'));
insert into k values ('l2', public.create_lead('{"name": "Borna", "phone": "01300000092"}', '{}'));
reset role;
-- Ayaan has sat in the stage for 20 days
update public.lead_stage_history set changed_at = now() - interval '20 days' where lead_id = (select id from k where name = 'l1');
update public.leads set created_at = now() - interval '20 days' where id = (select id from k where name = 'l1');
set local role authenticated;

select ok((select bool_and(r ? 'stage_since') from jsonb_array_elements(public.leads_list('{}') -> 'rows') r), 'every row has stage_since');
select ok((select (r ->> 'stage_since')::timestamptz < now() - interval '19 days' from jsonb_array_elements(public.leads_list('{}') -> 'rows') r
           where r ->> 'name' = 'Ayaan'), 'it is the last stage move');
select is((select jsonb_agg(r ->> 'name') from jsonb_array_elements(public.leads_list('{"stuck_days": 14}') -> 'rows') r),
    '["Ayaan"]'::jsonb, 'stuck_days keeps only leads that stayed that long');
select is((public.leads_list('{"stuck_days": 30}') ->> 'total')::int, 0, 'nobody has stayed 30 days');

-- moving the stage starts the count again
select public.move_lead_stage((select id from k where name = 'l1'),
    (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and is_open and is_active
     and id <> (select stage_id from public.leads where id = (select id from k where name = 'l1')) order by sort_order limit 1), null, null);
select is((public.leads_list('{"stuck_days": 14}') ->> 'total')::int, 0, 'a stage move starts the count again');

select * from finish();
rollback;
