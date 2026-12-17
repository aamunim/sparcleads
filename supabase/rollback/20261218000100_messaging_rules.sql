-- Rollback of 20261218000100_messaging_rules.sql: removes the STOP link trigger and the screen's two
-- calls. The saved messaging_policy stays; set_setting can still change it.
drop trigger if exists sms_messages_stop_link on public.sms_messages;
drop function if exists private.sms_stop_link();
drop function if exists public.messaging_rules_save(jsonb, integer);
drop function if exists public.messaging_rules();
drop function if exists private.messaging_policy_problem(jsonb);
drop function if exists private.messaging_policy_norm(jsonb);
drop function if exists private.hhmm_minutes(text);
