-- Rollback for 20261202000300_onboarding.sql
drop function if exists public.onboarding_checklist(), public.onboarding_finish(), public.apply_pack(text, text, boolean),
    public.onboarding_save_step(text, jsonb, boolean), public.onboarding_get(), public.slug_available(text),
    public.create_institution(text, text, text, text, text);
drop function if exists private.platform_number(text, integer);
drop table if exists public.onboarding_progress, public.institution_levels, public.config_packs, public.legal_acceptances;
delete from public.platform_config where key in ('self_serve_signup', 'trial_days', 'max_institutions_per_person');
alter table public.institutions drop column if exists phone, drop column if exists email, drop column if exists address,
    drop column if exists district, drop column if exists website, drop column if exists receipt_name,
    drop column if exists trial_ends_at, drop column if exists onboarding_finished_at, drop column if exists created_by;
