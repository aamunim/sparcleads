-- Rollback for 20261204000700_guardians.sql (the guardian columns on leads stay as they were)
drop function if exists public.guardian_delete(uuid), public.guardian_save(uuid, uuid, jsonb), public.lead_guardians(uuid);
drop trigger if exists leads_9_guardian_sync on public.leads;
drop trigger if exists institution_levels_applicant on public.institution_levels;
drop function if exists private.guardian_row(public.lead_guardians), private.guardian_to_lead(uuid), private.leads_guardian_sync(),
    private.levels_applicant_default();
drop table if exists public.lead_guardians;
drop function if exists private.lead_guardians_clean();
delete from public.app_settings where key = 'applicant';
delete from public.setting_definitions where key = 'applicant';
