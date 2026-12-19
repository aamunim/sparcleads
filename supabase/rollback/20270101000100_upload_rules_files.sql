-- Rollback for 20270101000100_upload_rules_files.sql. Stored objects in the lead-files bucket are kept;
-- remove them in the dashboard if wanted.
do $$
begin
    if to_regclass('storage.objects') is not null then
        drop policy if exists lead_files_write on storage.objects;
        drop policy if exists lead_files_read on storage.objects;
    end if;
end
$$;
drop function if exists public.lead_file_delete(uuid);
drop function if exists public.lead_files_list(uuid);
drop function if exists public.lead_file_add(uuid, uuid, text, text, integer, integer, integer, text, integer);
drop function if exists private.upload_rule_for(uuid, uuid);
drop function if exists public.lead_file_path_ok(text, boolean);
drop table if exists public.lead_files;
drop function if exists public.set_paper_passport(uuid, boolean, text, integer);
drop function if exists public.set_paper_upload_rule(uuid, text, integer, integer, integer, integer);
drop function if exists public.set_upload_defaults(integer, integer, integer, boolean);
drop function if exists public.upload_rules();
drop function if exists private.upload_defaults(uuid);
drop function if exists private.can_edit_upload_rules();
alter table public.admission_papers
    drop constraint if exists admission_papers_passport_size,
    drop constraint if exists admission_papers_size_pair,
    drop column if exists passport_face_pct, drop column if exists passport_bg, drop column if exists passport,
    drop column if exists pdf_max_kb, drop column if exists img_max_kb, drop column if exists img_height,
    drop column if exists img_width, drop column if exists upload_accept;
delete from public.app_settings where key = 'upload_rules';
delete from public.setting_definitions where key = 'upload_rules';
