-- Rollback of 20261206000100_support_chat.sql: the support chat, topics, crash reports and the feedback bucket's
-- policies go. Files already in the bucket stay until removed by hand.
do $$
begin
    if exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'feedback_messages') then
        alter publication supabase_realtime drop table public.feedback_messages;
    end if;
    if exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'feedback') then
        alter publication supabase_realtime drop table public.feedback;
    end if;
    if to_regclass('storage.objects') is not null then
        execute 'drop policy if exists feedback_write on storage.objects';
        execute 'drop policy if exists feedback_read on storage.objects';
    end if;
end
$$;
drop function if exists public.chat_send(uuid, text, jsonb, uuid, text, jsonb);
drop function if exists public.chat_react(uuid, text);
drop function if exists public.chat_delete(uuid);
drop function if exists public.chat_mark_read(uuid);
drop function if exists public.chat_topic_status(uuid, text);
drop function if exists public.chat_get(uuid, timestamptz, integer);
drop function if exists public.chat_unread();
drop function if exists public.chat_inbox(text, integer);
drop function if exists public.chat_open_topics();
drop function if exists public.feedback_old_files();
drop function if exists public.feedback_files_removed(uuid[]);
drop function if exists public.report_crash(text, text, text, text, text, text);
drop function if exists public.crash_inbox(boolean);
drop function if exists public.solve_crash(uuid, boolean);
drop function if exists private.feedback_can_read(text);
drop table if exists public.feedback_reads;
drop table if exists public.feedback_messages;
drop table if exists public.feedback;
drop table if exists public.crash_reports;
drop function if exists private.chat_status_line(text);
drop function if exists private.chat_institution(uuid);
drop function if exists private.chat_files(jsonb);
drop function if exists private.chat_of(uuid);
drop function if exists private.is_support();
delete from public.notifications where kind = 'feedback';
delete from public.notification_kinds where key = 'feedback';
