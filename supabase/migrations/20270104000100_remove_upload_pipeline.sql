-- irreversible: the owner dropped the upload pipeline (D251-D253); its files, records and settings are deleted for good
-- D254: remove the upload pipeline. Upload rules, lead files, server file services and the
-- lead-files storage bucket all go. The D251-D253 migrations stay in history, already applied.

-- the minute job that woke the file worker
do $$
begin
    if to_regclass('cron.job') is not null and exists (select 1 from cron.job where jobname = 'file-tick') then
        perform cron.unschedule('file-tick');
    end if;
end
$$;

-- storage: the policies, then the bucket and its objects (left in place if storage refuses; the
-- owner deletes the bucket from the dashboard then)
do $$
begin
    if to_regclass('storage.objects') is not null then
        execute 'drop policy if exists lead_files_write on storage.objects';
        execute 'drop policy if exists lead_files_read on storage.objects';
        begin
            perform set_config('storage.allow_delete_query', 'true', true);
            execute 'delete from storage.objects where bucket_id = ''lead-files''';
            execute 'delete from storage.buckets where id = ''lead-files''';
        exception when others then
            raise notice 'lead-files bucket not removed (%); delete it from the Storage dashboard', sqlerrm;
        end;
    end if;
end
$$;

-- D253 file services
drop function if exists public.file_worker_pdf_done(uuid, boolean, text, integer, text, integer);
drop function if exists public.file_worker_problem(uuid, text, text, text);
drop function if exists public.file_worker_test_done(uuid, text, boolean, text, text, integer);
drop function if exists public.file_worker_claim(integer);
drop function if exists public.file_service_test(text);
drop function if exists public.file_service_key_remove(text);
drop function if exists public.file_service_key_set(text, text);
drop function if exists public.file_services();
drop function if exists private.file_tick();
drop function if exists private.file_kick(boolean);
drop function if exists private.file_has_work();
drop function if exists private.file_service_json(uuid, text);
drop function if exists private.file_service_ready(uuid, text);
drop function if exists private.file_services_admin();
drop table if exists private.file_service_keys;
drop table if exists public.file_service_status;

-- D251/D252 lead files and upload rules
drop function if exists public.lead_file_delete(uuid);
drop function if exists public.lead_files_list(uuid);
drop function if exists public.lead_file_add(uuid, uuid, text, text, integer, integer, integer, text, integer);
drop function if exists private.upload_rule_for(uuid, uuid);
drop function if exists public.lead_file_path_ok(text, boolean);
drop function if exists public.set_paper_passport(uuid, boolean, text, integer);
drop function if exists public.set_paper_upload_rule(uuid, text, integer, integer, integer, integer);
drop function if exists public.set_upload_defaults(integer, integer, integer, boolean);
drop function if exists public.upload_rules();
drop function if exists private.upload_defaults(uuid);
drop function if exists private.can_edit_upload_rules();
drop table if exists public.lead_files;

delete from public.lead_activity where action in ('file_added', 'file_deleted');

alter table public.admission_papers
    drop constraint if exists admission_papers_passport_size,
    drop constraint if exists admission_papers_size_pair,
    drop column if exists passport_face_pct,
    drop column if exists passport_bg,
    drop column if exists passport,
    drop column if exists pdf_max_kb,
    drop column if exists img_max_kb,
    drop column if exists img_height,
    drop column if exists img_width,
    drop column if exists upload_accept;

delete from public.app_settings where key = 'upload_rules';
delete from public.setting_definitions where key = 'upload_rules';
