-- Rollback for 20261204000150_papers.sql
drop function if exists public.admission_papers_reorder(uuid[]), public.admission_paper_delete(uuid),
    public.admission_paper_save(uuid, jsonb), public.paper_place_suggestions(), public.set_paper_folder(uuid, text),
    public.set_paper_returned(uuid, uuid, boolean), public.set_lead_paper(uuid, uuid, jsonb), public.lead_papers(uuid),
    private.papers_missing(uuid, uuid), private.paper_courses(uuid, uuid);
drop trigger if exists institutions_seed_papers on public.institutions;
drop function if exists private.institutions_seed_papers(), private.seed_admission_papers(uuid);
drop table if exists public.lead_paper_folders, public.lead_papers, public.admission_papers;
