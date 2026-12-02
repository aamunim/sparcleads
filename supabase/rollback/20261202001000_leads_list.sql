-- Rollback for 20261202001000_leads_list.sql
drop function if exists public.leads_next_call_counts(), public.leads_list(jsonb), public.search_clean(text), public.lead_creators(),
    public.add_lead_phone(uuid, text), public.find_leads_by_contact(text, text, text, uuid), public.saved_filter_delete(uuid),
    public.saved_filter_save(uuid, text, jsonb, boolean), public.touch_lead(uuid), public.star_lead(uuid, boolean);
drop table if exists public.saved_filters, public.lead_views, public.lead_stars;
