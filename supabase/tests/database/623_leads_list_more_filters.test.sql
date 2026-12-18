-- Leads part ঘ (D237): the Admitted, Not Now reason, Batch, Papers and Campus visit filters of
-- leads_list, and the papers count on each row.
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');

-- two required papers for everyone, nothing else
delete from public.admission_papers where institution_id = '11111111-1111-4111-8111-111111111111';
insert into public.admission_papers (id, institution_id, name, is_required) values
    ('9a000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'SSC marksheet', true),
    ('9a000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'Photo', true);
insert into public.courses (id, institution_id, name) values ('c0000000-0000-4000-8000-000000000623', '11111111-1111-4111-8111-111111111111', 'BBA');
insert into public.batches (id, institution_id, course_id, name) values
    ('ba000000-0000-4000-8000-000000000623', '11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-000000000623', 'Spring');
insert into public.lost_reasons (id, institution_id, name) values
    ('10000000-0000-4000-8000-000000000623', '11111111-1111-4111-8111-111111111111', 'Too far');

insert into public.leads (id, institution_id, name, phone, stage_id)
select v.id::uuid, '11111111-1111-4111-8111-111111111111', v.name, v.phone, s.id
from (values
    ('1e000000-0000-4000-8000-000000000001', 'All papers', '01300006231'),
    ('1e000000-0000-4000-8000-000000000002', 'Some papers', '01300006232'),
    ('1e000000-0000-4000-8000-000000000003', 'No papers', '01300006233')) v(id, name, phone)
join public.pipeline_stages s on s.institution_id = '11111111-1111-4111-8111-111111111111' and s.key = 'new';
insert into public.leads (id, institution_id, name, phone, stage_id, admitted_at, admitted_course_id, admitted_batch_id, closed_at)
select '1e000000-0000-4000-8000-000000000004', '11111111-1111-4111-8111-111111111111', 'Admitted', '01300006234', s.id,
    now(), 'c0000000-0000-4000-8000-000000000623', 'ba000000-0000-4000-8000-000000000623', now()
from public.pipeline_stages s where s.institution_id = '11111111-1111-4111-8111-111111111111' and s.key = 'admitted';
insert into public.leads (id, institution_id, name, phone, stage_id, lost_reason_id, lost_at, closed_at)
select '1e000000-0000-4000-8000-000000000005', '11111111-1111-4111-8111-111111111111', 'Not now', '01300006235', s.id,
    '10000000-0000-4000-8000-000000000623', now(), now()
from public.pipeline_stages s where s.institution_id = '11111111-1111-4111-8111-111111111111' and s.kind = 'lost' limit 1;

insert into public.lead_papers (institution_id, lead_id, paper_id, status, copy_type) values
    ('11111111-1111-4111-8111-111111111111', '1e000000-0000-4000-8000-000000000001', '9a000000-0000-4000-8000-000000000001', 'received', 'original'),
    ('11111111-1111-4111-8111-111111111111', '1e000000-0000-4000-8000-000000000001', '9a000000-0000-4000-8000-000000000002', 'received', 'photocopy'),
    ('11111111-1111-4111-8111-111111111111', '1e000000-0000-4000-8000-000000000002', '9a000000-0000-4000-8000-000000000001', 'received', 'photocopy');
insert into public.lead_visits (institution_id, lead_id, status, planned_at, visited_at) values
    ('11111111-1111-4111-8111-111111111111', '1e000000-0000-4000-8000-000000000001', 'visited', now() - interval '2 days', now() - interval '2 days'),
    ('11111111-1111-4111-8111-111111111111', '1e000000-0000-4000-8000-000000000002', 'planned', now() - interval '1 hour', null);

select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;

create function pg_temp.names(p jsonb) returns text language sql as $$
    select string_agg(r ->> 'name', ', ' order by r ->> 'name') from jsonb_array_elements(public.leads_list(p) -> 'rows') r
$$;

select is(pg_temp.names('{}'), 'All papers, No papers, Some papers', 'closed leads stay hidden without these filters');
select is(pg_temp.names('{"papers": "all"}'), 'All papers', 'papers: all received');
select is(pg_temp.names('{"papers": "missing"}'), 'Some papers', 'papers: some missing');
select is(pg_temp.names('{"papers": "none"}'), 'Admitted, No papers', 'papers: none yet, admitted leads included');
select is(pg_temp.names('{"papers": "originals"}'), 'All papers', 'papers: originals with us');
select is(pg_temp.names('{"admitted": "this_month"}'), 'Admitted', 'admitted this month shows the closed admitted lead');
select is(pg_temp.names('{"batch_ids": ["ba000000-0000-4000-8000-000000000623"]}'), 'Admitted', 'batch filter');
select is(pg_temp.names('{"lost_reason_ids": ["10000000-0000-4000-8000-000000000623"]}'), 'Not now', 'Not Now reason filter');
select is(pg_temp.names('{"visit": "visited"}'), 'All papers', 'visit: visited');
select is(pg_temp.names('{"visit": "overdue"}'), 'Some papers', 'visit: planned and late');
select is(pg_temp.names('{"visit": "never"}'), 'No papers', 'visit: never planned');

select is((select r -> 'papers' from jsonb_array_elements(public.leads_list('{"q": "Some papers"}') -> 'rows') r),
    '{"required": 2, "received": 1}'::jsonb, 'a row carries its papers count');
select is((select r -> 'papers' from jsonb_array_elements(public.leads_list('{"q": "Not now"}') -> 'rows') r),
    'null'::jsonb, 'no papers count on a Not Now lead');
select ok((select (r ->> 'admitted_at') is not null from jsonb_array_elements(public.leads_list('{"q": "Admitted"}') -> 'rows') r),
    'the admitted time is on the row');

select * from finish();
rollback;
