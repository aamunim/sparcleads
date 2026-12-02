-- Rollback for 20261202001500_members.sql
drop function if exists public.member_update(uuid, text, boolean), public.members_list();
