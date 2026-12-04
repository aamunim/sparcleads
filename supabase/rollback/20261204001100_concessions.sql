-- Rollback for 20261204001100_concessions.sql
drop function if exists public.request_concession(uuid, uuid, text), public.concessions_for(uuid), public.concession_type_delete(uuid),
    public.concession_type_save(uuid, jsonb), public.concession_types_list();
drop function if exists private.concession_check(public.lead_negotiations, public.concession_types), private.has_admitted_sibling(uuid);
drop trigger if exists institutions_seed_concessions on public.institutions;
drop function if exists private.institutions_seed_concessions(), private.seed_concession_types(uuid);
alter table public.fee_discounts drop column if exists concession_type_id;
drop table if exists public.concession_types;
