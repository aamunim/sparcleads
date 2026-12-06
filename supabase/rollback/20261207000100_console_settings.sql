-- Rollback of 20261207000100_console_settings.sql
drop function if exists public.platform_support_unread();
drop function if exists public.platform_institution_overview(uuid);
drop function if exists public.platform_note_add(uuid, text);
drop table if exists public.platform_notes;
drop function if exists public.platform_institutions_list(jsonb);
drop function if exists private.institution_row(public.institutions);
drop function if exists public.platform_settings_save(jsonb, text);
drop function if exists public.platform_settings();
drop function if exists private.platform_setting_clean(text, text, jsonb);
drop function if exists private.platform_setting_keys();
delete from public.platform_config where key in ('proration', 'credit_expiry_months', 'low_balance_pct', 'duplicate_payment', 'past_due_days');
