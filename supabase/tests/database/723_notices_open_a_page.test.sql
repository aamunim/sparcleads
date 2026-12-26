-- Every notice has a page to open (D394).
begin;
create extension if not exists pgtap with schema extensions;
select plan(4);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'a@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key, status) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner', 'active');

select private.notify('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'visit', 'V', '', '{}') is not null as sent \gset
select is((select data ->> 'route' from public.notifications where title = 'V'), '/visits', 'visits of today open the visits page');
select private.notify('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'visit', 'L', '', '{"lead_id": "x"}') is not null as sent \gset
select is((select data from public.notifications where title = 'L'), '{"lead_id": "x"}'::jsonb, 'one visit keeps its lead');
select private.notify('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'billing', 'B', '', '{}') is not null as sent \gset
select is((select data ->> 'route' from public.notifications where title = 'B'), '/plan', 'a bill opens the plan');
select private.notify('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'security', 'S', '', '{}') is not null as sent \gset
select is((select data from public.notifications where title = 'S'), '{}'::jsonb, 'other notices are not changed');

select * from finish();
rollback;
