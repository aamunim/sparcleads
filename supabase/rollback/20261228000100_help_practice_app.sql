-- Rollback of 20261228000100_help_practice_app.sql: removes the practice calls and the starter content
-- (content the platform changed since is kept).
drop function if exists public.practice_seed_mine(boolean);
drop function if exists public.practice_status();
drop function if exists private.practice_tick(uuid, uuid);
delete from public.help_tours where key in ('home', 'leads', 'lead') and version = 1;
delete from public.help_tips where tip_key in ('home.next_calls', 'leads.search', 'lead.next_call', 'lead.not_now');
delete from public.help_articles where key in ('first-day', 'add-lead', 'after-call', 'next-call', 'stages', 'admit',
    'reports-basics', 'calls-not-saving') and version = 1;
