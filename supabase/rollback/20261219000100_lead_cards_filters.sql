-- Rollback of 20261219000100_lead_cards_filters.sql: removes the three calls and the two settings.
-- Saved values of lead_cards / lead_filters go with their definitions.
drop function if exists public.set_list_design_all(text);
drop function if exists public.lead_filters_save(jsonb, integer);
drop function if exists public.lead_filter_settings();
drop function if exists private.lead_filters_norm(jsonb);
delete from public.app_settings where key in ('lead_cards', 'lead_filters');
delete from public.setting_definitions where key in ('lead_cards', 'lead_filters');
