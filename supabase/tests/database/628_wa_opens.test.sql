-- WhatsApp opens (D242, §2.41 6.6): logging an open, the answer on return (write, link, take back,
-- restore), the template row, a hand delete following through, the lead card and the list filter.
begin;
create extension if not exists pgtap with schema extensions;
select plan(32);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bilal@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, name_bn, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'টেস্ট ওয়ান', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'team_leader');
insert into public.memberships (institution_id, user_id, role_key, team_lead_id) values
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor', 'b0000000-0000-4000-8000-00000000000b');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
update public.profiles set full_name = 'Kamal' where id = 'c0000000-0000-4000-8000-00000000000c';

create temp table k (name text primary key, id uuid);
grant all on k to authenticated, anon;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated, anon;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table act (id bigint);
grant all on act to authenticated;

insert into public.leads (id, institution_id, name, phone, stage_id, assigned_to, created_by)
select v.id::uuid, '11111111-1111-4111-8111-111111111111', v.name, v.phone, s.id,
    'c0000000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c'
from (values
    ('1e000000-0000-4000-8000-000000000001', 'Rahim Uddin', '01300006281'),
    ('1e000000-0000-4000-8000-000000000002', 'Nila Akter', '01300006282'),
    ('1e000000-0000-4000-8000-000000000003', 'Sumon Das', '01300006283')) v(id, name, phone)
join public.pipeline_stages s on s.institution_id = '11111111-1111-4111-8111-111111111111' and s.key = 'new';
insert into k values ('l1', '1e000000-0000-4000-8000-000000000001'), ('l2', '1e000000-0000-4000-8000-000000000002'),
    ('l3', '1e000000-0000-4000-8000-000000000003');
insert into public.message_templates (id, institution_id, name, body, is_shared, owner_id)
values ('7e000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Fee info', 'Fee is 5000', true, null);
set local role authenticated;

-- 1–4. logging an open
select pg_temp.as_user('c');
insert into k values ('o1', public.log_wa_open('open-0001', pg_temp.s('l1'), 'lead_page', null, true, null, false));
select isnt(pg_temp.s('o1'), null, 'an open is logged');
select is(public.log_wa_open('open-0001', pg_temp.s('l1'), 'lead_page', null, true, null, false), pg_temp.s('o1'),
    'the same client id is the same open');
select throws_ok($$ select public.log_wa_open('x', pg_temp.s('l1'), 'lead_page') $$, '22023', 'Bad client id.', 'a bad client id is refused');
insert into k values ('o0', public.log_wa_open('open-0000', pg_temp.s('l2'), 'weird', null, false, now() - interval '10 days', false));
select ok((select opened_at = now() - interval '2 days' and source = 'other' from public.wa_opens where id = pg_temp.s('o0')),
    'an old phone time is kept within 2 days, an unknown source is other');

-- 5–7. "sent" writes a WhatsApp message row
insert into k values ('c1', public.set_wa_open_result('open-0001', 'sent', 25, now()));
select ok((select channel = 'whatsapp' and media = 'message' and direction = 'outgoing' and source = 'app' and deleted_at is null
    and user_id = 'c0000000-0000-4000-8000-00000000000c' from public.call_logs where id = pg_temp.s('c1')), 'sent writes a WhatsApp message');
select ok((select result = 'sent' and call_log_id = pg_temp.s('c1') and away_sec = 25 from public.wa_opens where id = pg_temp.s('o1')),
    'the open is sent and linked');
select is(public.set_wa_open_result('open-0001', 'sent'), pg_temp.s('c1'), 'answering again changes nothing');

-- 8–10. "nothing" takes it back, "sent" brings the same row back
select is(public.set_wa_open_result('open-0001', 'nothing'), pg_temp.s('c1'), 'nothing keeps the link');
reset role;
select ok((select deleted_at is not null from public.call_logs where id = pg_temp.s('c1')), 'nothing takes the row back');
set local role authenticated;
select pg_temp.as_user('c');
select public.set_wa_open_result(pg_temp.s('o1')::text, 'sent');
reset role;
select ok((select deleted_at is null from public.call_logs where id = pg_temp.s('c1'))
    and (select result = 'sent' from public.wa_opens where id = pg_temp.s('o1')), 'sent again restores the same row (by id too)');
set local role authenticated;
select pg_temp.as_user('c');

-- 11–12. "called" swaps the message for a WhatsApp call
insert into k values ('c2', public.set_wa_open_result('open-0001', 'called'));
reset role;
select ok((select media = 'voice' and outcome = 'connected' and channel = 'whatsapp' from public.call_logs where id = pg_temp.s('c2')),
    'called writes a WhatsApp call');
select ok((select deleted_at is not null from public.call_logs where id = pg_temp.s('c1')), 'and takes the message back');
set local role authenticated;
select pg_temp.as_user('c');

-- 13–15. a template open with no answer still records the template as sent
insert into k values ('o2', public.log_wa_open('open-0002', pg_temp.s('l2'), 'template', '7e000000-0000-4000-8000-000000000001', true, null, true));
insert into k values ('c3', public.set_wa_open_result('open-0002', 'unknown', 3, now()));
reset role;
select is((select notes from public.call_logs where id = pg_temp.s('c3')), 'Template: Fee info (edited)', 'the template row is written');
select is((select use_count from public.message_templates where id = '7e000000-0000-4000-8000-000000000001'), 1, 'the template is counted');
select ok((select result = 'unknown' and not estimated_sent from public.wa_opens where id = pg_temp.s('o2')),
    'the open stays not sure, and 3 s away is not "probably sent"');
set local role authenticated;
select pg_temp.as_user('c');

-- 16–18. a synced WhatsApp message in the window is linked, not doubled; "nothing" only unlinks it
reset role;
select set_config('request.jwt.claims', '', true);
insert into public.call_logs (id, institution_id, lead_id, user_id, called_at, outcome, direction, source, channel, media, device_id, device_call_id)
values ('ca000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', pg_temp.s('l3'),
    'c0000000-0000-4000-8000-00000000000c', now(), 'message', 'outgoing', 'whatsapp', 'whatsapp', 'message', 'dev-1', 'wa-1');
set local role authenticated;
select pg_temp.as_user('c');
select public.log_wa_open('open-0003', pg_temp.s('l3'), 'lead_list', null, false, null, false);
select is(public.set_wa_open_result('open-0003', 'sent'), 'ca000000-0000-4000-8000-000000000001'::uuid, 'a synced message is linked');
select is(public.set_wa_open_result('open-0003', 'nothing'), null, 'nothing unlinks a synced message');
reset role;
select ok((select deleted_at is null from public.call_logs where id = 'ca000000-0000-4000-8000-000000000001'),
    'the synced message is never deleted');
set local role authenticated;
select pg_temp.as_user('c');

-- 19–20. deleting the linked row by hand makes the open "nothing"; restoring it makes it sent again
select public.log_wa_open('open-0004', pg_temp.s('l2'), 'lead_page', null, true, null, false);
insert into k values ('c4', public.set_wa_open_result('open-0004', 'sent'));
insert into act select public.delete_call_log(pg_temp.s('c4'), 'mistake');
select is((select result from public.wa_opens where client_id = 'open-0004'), 'nothing', 'a hand delete makes the open nothing');
select public.restore_deleted((select id from act));
select is((select result from public.wa_opens where client_id = 'open-0004'), 'sent', 'a restore makes it sent again');

-- 21–22. who may answer
select pg_temp.as_user('a');
select lives_ok($$ select public.set_wa_open_result(pg_temp.s('o2')::text, 'nothing') $$, 'an admin may fix anyone''s open');
reset role;
select ok((select deleted_at is not null from public.call_logs where id = pg_temp.s('c3')), 'the template row is taken back');
set local role authenticated;
select pg_temp.as_user('b');
select throws_ok($$ select public.set_wa_open_result('open-0004', 'nothing') $$, 'P0002', 'WhatsApp open not found.',
    'others'' opens are not found without leads.edit_all');

-- 24–25. "probably sent" and replies
select pg_temp.as_user('c');
select public.log_wa_open('open-0005', pg_temp.s('l3'), 'lead_list', null, true, null, false);
select public.set_wa_open_result('open-0005', 'unknown', 40, now());
select ok((select estimated_sent from public.wa_opens where client_id = 'open-0005'), 'text and 40 s away is probably sent');
reset role;
select set_config('request.jwt.claims', '', true);
insert into public.call_logs (institution_id, lead_id, user_id, called_at, outcome, direction, source, channel, media, device_id, device_call_id)
values ('11111111-1111-4111-8111-111111111111', pg_temp.s('l3'), 'c0000000-0000-4000-8000-00000000000c', now(), 'message',
    'incoming', 'whatsapp', 'whatsapp', 'message', 'dev-1', 'wa-2');
set local role authenticated;
select pg_temp.as_user('c');
select is((public.lead_wa_summary(pg_temp.s('l3')) ->> 'replies')::int, 1, 'a reply after an open is counted');

-- 26–28. the lead card
select is(public.lead_wa_summary(pg_temp.s('l2')) - 'days' - 'unsure',
    '{"opens": 3, "sent": 1, "called": 0, "estimated": 0, "replies": 0}'::jsonb, 'the totals');
select is(jsonb_array_length(public.lead_wa_summary(pg_temp.s('l2')) -> 'days'), 2, 'one line per day per person');
select is(jsonb_array_length(public.lead_wa_summary(pg_temp.s('l3')) -> 'unsure'), 1, 'the not sure opens to fix');

-- 29–32. the list: ⚡ WhatsApp opens filter, today's opens on the row, the sort
select is((select jsonb_agg(r ->> 'name' order by r ->> 'name') from jsonb_array_elements(
    public.leads_list('{"activity": {"kind": "wa_open", "outcome": "sent", "when": "7d"}}') -> 'rows') r),
    '["Nila Akter"]'::jsonb, 'opened and sent');
select is((select jsonb_agg(r ->> 'name' order by r ->> 'name') from jsonb_array_elements(
    public.leads_list('{"activity": {"kind": "wa_open", "outcome": "replied", "when": "7d"}}') -> 'rows') r),
    '["Sumon Das"]'::jsonb, 'replied after an open');
select is((select r -> 'wa' from jsonb_array_elements(public.leads_list('{}') -> 'rows') r where r ->> 'name' = 'Nila Akter'),
    '{"opens": 2, "sent": 1}'::jsonb, 'today''s opens on the row');
select is(public.leads_list('{"sort": "wa_last_open"}') #>> '{rows,0,name}' is not null, true, 'the last open sort works');

select * from finish();
rollback;
