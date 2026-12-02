-- The Leads tab: list, search, filters, duplicates, stars, saved filters (spec §2.4–§2.6, §2.10, §2.18).
begin;
create extension if not exists pgtap with schema extensions;
select plan(22);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');

-- leads made as the database owner (system writes): one in another institution with the same number
insert into public.leads (institution_id, name, phone, guardian_name, stage_id, next_follow_up_at, rating, notes, assigned_to, created_at)
select '11111111-1111-4111-8111-111111111111', v.name, v.phone, v.guardian, s.id, v.nf, v.rating, v.notes, v.owner::uuid, v.created
from (values
    ('Rahim Uddin', '01711000001', 'Karim Uddin', now() - interval '1 day', 'hot', 'Wants hostel', 'c0000000-0000-4000-8000-00000000000c', now() - interval '3 days'),
    ('Nusrat Jahan', '01811000002', null, now() + interval '30 days', 'warm', null, null, now() - interval '2 days'),
    ('Sumon Ali', '01911000003', null, null, null, 'Asked about fees', null, now() - interval '1 day')) v(name, phone, guardian, nf, rating, notes, owner, created)
join public.pipeline_stages s on s.institution_id = '11111111-1111-4111-8111-111111111111' and s.key = 'new';
insert into public.leads (institution_id, name, phone, stage_id)
select '11111111-1111-4111-8111-111111111111', 'Old Admit', '01611000004', id from public.pipeline_stages
where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'admitted';
insert into public.leads (institution_id, name, phone, stage_id)
select '22222222-2222-4222-8222-222222222222', 'Elsewhere', '01511000005', id from public.pipeline_stages
where institution_id = '22222222-2222-4222-8222-222222222222' and key = 'new';

select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;

select is((public.leads_list()) ->> 'total', '3', 'the list hides closed leads by default');
select is((public.leads_list()) #>> '{rows,0,name}', 'Rahim Uddin', 'sorted by next call, overdue first');
select is((public.leads_list('{"sort": "name"}')) #>> '{rows,0,name}', 'Nusrat Jahan', 'name A–Z');
select is((public.leads_list('{"q": "admit"}')) ->> 'total', '1', 'a search includes closed leads');
select is((public.leads_list('{"q": "+880 1811"}')) #>> '{rows,0,name}', 'Nusrat Jahan', 'numbers match from 3 digits, +880 ignored');
select is((public.leads_list('{"q": "০১৯১১"}')) #>> '{rows,0,name}', 'Sumon Ali', 'Bangla digits work');
select is((public.leads_list('{"q": "karim"}')) #>> '{rows,0,match}', 'guardian', 'the card says where it matched');
select is((public.leads_list('{"q": "fees"}')) ->> 'total', '0', 'notes are not searched by default');
select is((public.leads_list('{"q": "fees", "notes_too": true}')) ->> 'total', '1', 'unless asked');
select is((public.leads_list('{"ratings": ["hot", "none"]}')) ->> 'total', '2', 'rating filter, with "no rating"');
select is((public.leads_list('{"assigned_to": ["none"]}')) ->> 'total', '2', 'unassigned filter');
select is((public.leads_list('{"next_call": "overdue"}')) ->> 'total', '1', 'overdue next calls');
select is((public.leads_list('{"next_call": "not_set"}')) ->> 'total', '1', 'no next call');
select is((public.leads_list('{"limit": 2, "offset": 2}')) #>> '{rows,0,name}', 'Sumon Ali', 'pages are stable');
select is((public.leads_next_call_counts()) ->> 'overdue', '1', 'group counts');

-- Duplicates stay inside the institution
select is(jsonb_array_length(public.find_leads_by_contact('+8801711000001')), 1, 'a known number warns');
select is(jsonb_array_length(public.find_leads_by_contact('01511000005')), 0, 'a number of another institution does not');
select lives_ok($$select public.add_lead_phone((select id from public.leads where name = 'Rahim Uddin'), '01311000009')$$,
    'a number is added to an existing lead');
select is(jsonb_array_length(public.find_leads_by_contact('01311000009')), 1, 'and found from then on');

-- Stars and saved filters, as the counsellor
select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal1"}', true);
select lives_ok($$select public.star_lead((select id from public.leads where name = 'Rahim Uddin'), true)$$, 'a counsellor stars their lead');
select is((public.leads_list('{"starred": true}')) ->> 'total', '1', 'and finds it under starred');
select throws_ok($$select public.saved_filter_save(null, 'Hot', '{"ratings": ["hot"]}', true)$$, '42501', null,
    'only admins share filters');

select * from finish();
rollback;
