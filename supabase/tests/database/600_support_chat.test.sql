-- Contact developer (§8.1, 8-A): the chat, topics and their status, reactions, delete within 5 minutes, seen
-- marks, support's inbox and notices, and crash reports counted by signature.
begin;
create extension if not exists pgtap with schema extensions;
select plan(36);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bina@test.invalid'),
    ('f0000000-0000-4000-8000-00000000000f', 'support@test.invalid');
insert into public.profiles (id, full_name) values
    ('a0000000-0000-4000-8000-00000000000a', 'Asha Khan'), ('b0000000-0000-4000-8000-00000000000b', 'Bina Das'),
    ('f0000000-0000-4000-8000-00000000000f', 'Support Person')
on conflict (id) do update set full_name = excluded.full_name;
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111');
insert into public.platform_admins (user_id, role) values ('f0000000-0000-4000-8000-00000000000f', 'support');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated',
        'aal', case when p = 'f' then 'aal2' else 'aal1' end)::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table t (name text primary key, v text);
grant all on t to authenticated;

set local role authenticated;
select pg_temp.as_user('a');
select throws_ok($$select public.chat_send(null, '   ')$$, '22023', null, 'An empty message is refused');
insert into t values ('topic', public.chat_send(null, 'The lead list does not load', '[]', null, 'bug', '{"app": "1.4.0"}'));
select is((select count(*)::int from public.feedback where user_id = auth.uid() and kind = 'bug' and status = 'new'), 1,
    'A problem opens a topic');
select is((select from_institution::text from public.feedback limit 1), '11111111-1111-4111-8111-111111111111',
    'The topic notes where the person was working');
insert into t values ('topic_id', (select id::text from public.feedback limit 1));
insert into t values ('hello', public.chat_send(null, 'Also, hello', '[{"path": "a0000000-0000-4000-8000-00000000000a/shot.png"},
    {"path": "b0000000-0000-4000-8000-00000000000b/not-mine.png"}]'));
select is((select jsonb_array_length(files) from public.feedback_messages where id = (select v::uuid from t where name = 'hello')), 1,
    'Only pictures in my own folder are kept');
select throws_ok($$select public.chat_send(null, 'x', '[]', null, 'complaint')$$, '22023', null, 'Unknown topic kinds are refused');
select throws_ok($$select public.chat_get('b0000000-0000-4000-8000-00000000000b')$$, '42501', null, 'Another person''s chat is closed');
select throws_ok($$select public.chat_inbox()$$, '42501', null, 'The inbox is for support only');
select is(public.chat_unread(), 0, 'Nothing unread yet');

select pg_temp.as_user('b');
select is((select count(*)::int from public.feedback_messages), 0, 'Another person cannot see my chat');
select throws_ok($$select public.chat_topic_status((select v::uuid from t where name = 'topic_id'), 'done')$$, 'P0002', null,
    'Another person cannot touch my topic');

select pg_temp.as_user('f');
select is(jsonb_array_length(public.chat_inbox()), 1, 'Support sees the chat in the inbox');
select is((public.chat_inbox() -> 0 ->> 'unread')::int, 2, 'with two unread messages');
select is((public.chat_inbox() -> 0 ->> 'open_topics')::int, 1, 'and one open topic');
select is(public.chat_open_topics() -> 0 ->> 'kind', 'bug', 'Open topics are listed');
select is(public.chat_get('a0000000-0000-4000-8000-00000000000a') #>> '{person,institutions,0,name}', 'Test One',
    'Support sees where the person works');
insert into t values ('reply', public.chat_send('a0000000-0000-4000-8000-00000000000a', 'Looking into it',
    '[]', (select v::uuid from t where name = 'topic')));
select is((select status from public.feedback), 'seen', 'A reply in a new topic marks it seen');
select is((select topic_id::text from public.feedback_messages where id = (select v::uuid from t where name = 'reply')),
    (select v from t where name = 'topic_id'), 'A reply joins the topic it answers');
select is((public.chat_inbox() -> 0 ->> 'unread')::int, 0, 'Replying marks the chat read for support');
select lives_ok($$select public.chat_topic_status((select v::uuid from t where name = 'topic_id'), 'done')$$, 'Support solves the topic');
reset role;
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-4000-8000-00000000000a' and kind = 'feedback'), 2,
    'The person is told about the reply and the solve');
set local role authenticated;

select pg_temp.as_user('a');
select is(public.chat_unread(), 1, 'The reply is unread (status lines do not count)');
select ok(public.chat_get() ->> 'seen_up_to' is not null, 'Support''s seen mark shows');
select lives_ok($$select public.chat_mark_read()$$, 'Marking read');
select is(public.chat_unread(), 0, 'Nothing unread after reading');
select is(public.chat_react((select v::uuid from t where name = 'reply'), '👍') #>> '{👍,0}', 'a0000000-0000-4000-8000-00000000000a',
    'A reaction is added');
select is(public.chat_react((select v::uuid from t where name = 'reply'), '👍'), '{}'::jsonb, 'and removed when sent again');
select throws_ok($$select public.chat_delete((select v::uuid from t where name = 'reply'))$$, '42501', null,
    'Only my own messages can be deleted');
select lives_ok($$select public.chat_send(null, 'Still broken', '[]', (select v::uuid from t where name = 'reply'))$$,
    'Writing in a solved topic');
select is((select status from public.feedback), 'new', 'opens it again');
select lives_ok($$select public.chat_delete((select v::uuid from t where name = 'topic'))$$, 'Deleting the topic card');
select is((select count(*)::int from public.feedback), 0, 'takes the topic with it');

-- Crash reports
select pg_temp.as_user('a');
insert into t values ('crash', public.report_crash('NullPointerException', 'x was null', 'at Leads.kt:10', 'leads', '1.4.0', 'Leads.kt:10'));
select is(public.report_crash('NullPointerException', 'x was null', 'at Leads.kt:10', 'leads', '1.4.0', 'Leads.kt:10')::text,
    (select v from t where name = 'crash'), 'The same crash is one row');
reset role;
select is((select count from public.crash_reports), 1, 'The same person within a minute is not counted again');
set local role authenticated;
select pg_temp.as_user('b');
select public.report_crash('NullPointerException', 'x was null', 'at Leads.kt:10', 'leads', '1.4.0', 'Leads.kt:10');
select pg_temp.as_user('f');
select is((public.crash_inbox() -> 0 ->> 'people')::int, 2, 'Support sees two people hit it');
select public.solve_crash((select v::uuid from t where name = 'crash'), true);
select is(jsonb_array_length(public.crash_inbox()), 0, 'A solved crash leaves the open list');
select pg_temp.as_user('a');
select public.report_crash('NullPointerException', 'x was null', 'at Leads.kt:10', 'leads', '1.5.0', 'Leads.kt:10');
select pg_temp.as_user('f');
select is(public.crash_inbox() -> 0 ->> 'status', 'open', 'It opens again when it comes back on a new version');

select * from finish();
rollback;
