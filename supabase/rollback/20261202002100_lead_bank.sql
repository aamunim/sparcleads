-- Rollback for 20261202002100_lead_bank.sql
drop function if exists public.bank_summary(text), public.bank_list(text, uuid, boolean, text, boolean, boolean, integer),
    public.bank_ids(text, uuid, boolean, text, boolean, boolean), public.bank_list_save(uuid, text), public.bank_list_delete(uuid),
    public.bank_import(uuid, jsonb), public.bank_pull(uuid[], uuid, uuid[], uuid), public.bank_return(uuid[], text, integer),
    public.bank_set(uuid[], text, uuid), public.bank_delete(uuid[]), public.bank_history(uuid), public.bank_directory(timestamptz),
    private.bank_row_json(public.lead_bank), private.bank_rest_until(uuid, integer), private.bank_can();
drop trigger if exists leads_claim_bank on public.leads;
drop function if exists private.leads_claim_bank();
-- hidden bank leads stay deleted; they become normal deleted leads
update public.leads set banked_at = null where banked_at is not null;
drop table if exists public.lead_bank;
drop table if exists public.lead_bank_lists;
drop function if exists private.lead_bank_after_delete(), private.lead_bank_touch();
drop trigger if exists roles_bank_default on public.roles;
drop function if exists private.roles_bank_default();
update public.roles set permissions = array_remove(permissions, 'bank.manage') where 'bank.manage' = any (permissions);
delete from public.permissions where key = 'bank.manage';
