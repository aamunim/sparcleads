-- Rollback for 20261202002500_bulk_actions.sql
drop function if exists public.bulk_tags(uuid[], uuid[], uuid[]), public.add_lead_note(uuid[], text),
    public.bulk_set_rating(uuid[], text), private.bulk_editable(uuid[]);
