-- Leads part ছ (D240): campaign_stats and saving campaigns through lookup_save.
begin;
create extension if not exists pgtap with schema extensions;
select plan(8);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
insert into public.campaigns (id, institution_id, name, cost) values
    ('ca000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Spring ad', 5000),
    ('ca000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'School seminar', null);

insert into public.leads (id, institution_id, name, phone, stage_id, campaign_id)
select v.id::uuid, '11111111-1111-4111-8111-111111111111', v.name, v.phone, s.id, 'ca000000-0000-4000-8000-000000000001'
from (values
    ('1e000000-0000-4000-8000-000000000001', 'Anis', '01300006261'),
    ('1e000000-0000-4000-8000-000000000002', 'Bina', '01300006262')) v(id, name, phone)
join public.pipeline_stages s on s.institution_id = '11111111-1111-4111-8111-111111111111' and s.key = 'new';
insert into public.leads (id, institution_id, name, phone, stage_id, campaign_id, admitted_at, closed_at)
select '1e000000-0000-4000-8000-000000000003', '11111111-1111-4111-8111-111111111111', 'Chaya', '01300006263', s.id,
    'ca000000-0000-4000-8000-000000000001', now(), now()
from public.pipeline_stages s where s.institution_id = '11111111-1111-4111-8111-111111111111' and s.key = 'admitted';
insert into public.leads (id, institution_id, name, phone, stage_id)
select '1e000000-0000-4000-8000-000000000004', '11111111-1111-4111-8111-111111111111', 'Dipu', '01300006264', s.id
from public.pipeline_stages s where s.institution_id = '11111111-1111-4111-8111-111111111111' and s.key = 'new';

select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;

select is(jsonb_array_length(public.campaign_stats()), 1, 'only campaigns with leads are listed');
select is(public.campaign_stats() -> 0,
    '{"campaign_id": "ca000000-0000-4000-8000-000000000001", "leads": 3, "open": 2, "admitted": 1}'::jsonb,
    'leads, open leads and admissions of a campaign');

select lives_ok($$ select public.lookup_save('campaigns', null,
    '{"name": "Fair stall", "cost": 12000, "start_date": "2026-12-01", "end_date": "2026-12-03", "sort_order": 30}') $$,
    'an admin adds a campaign with cost and dates');
select is((select cost from public.campaigns where name = 'Fair stall'), 12000.00::numeric(12, 2), 'the cost is kept');
select throws_ok($$ select public.lookup_save('campaigns', 'ca000000-0000-4000-8000-000000000002',
    '{"start_date": "2026-12-10", "end_date": "2026-12-01"}') $$, '23514', null, 'the end cannot be before the start');
select throws_ok($$ select public.lookup_save('campaigns', 'ca000000-0000-4000-8000-000000000002', '{"cost": -5}') $$,
    '23514', null, 'the cost cannot be negative');

select throws_ok($$ select public.lookup_delete('campaigns', 'ca000000-0000-4000-8000-000000000001') $$,
    '23503', '3 leads came from this campaign. Switch it off instead.', 'a campaign that leads came from is not deleted');
select lives_ok($$ select public.lookup_delete('campaigns', 'ca000000-0000-4000-8000-000000000002') $$,
    'a campaign without leads is deleted');

select * from finish();
rollback;
