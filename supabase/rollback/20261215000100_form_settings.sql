-- Rollback of 20261215000100_form_settings.sql: drops the new functions. publish_form, public_form_info and
-- form_entry_accepted keep the D230 bodies until the earlier migrations are re-applied; they and the private helpers they call only add checks and
-- custom fields, so leaving them is safe.
drop function if exists public.forms_overview();
drop function if exists public.form_settings(text);
drop function if exists public.form_protection_test(text, jsonb, jsonb);
