-- D254: the upload pipeline (D251-D253) is gone. Since D372 lead_files is back in another shape: files in the institution's Drive.
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

select hasnt_column('public', 'lead_files', 'original_bytes', 'the old lead_files is dropped');
select hasnt_table('public', 'file_service_status', 'file_service_status is dropped');
select hasnt_table('private', 'file_service_keys', 'file_service_keys is dropped');
select hasnt_column('public', 'admission_papers', 'upload_accept', 'papers have no upload rule');
select hasnt_column('public', 'admission_papers', 'passport', 'papers have no passport flag');
select is((select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname in ('public', 'private')
             and p.proname in ('upload_rules', 'set_upload_defaults', 'set_paper_upload_rule', 'set_paper_passport',
                               'lead_file_path_ok',
                               'upload_rule_for', 'upload_defaults', 'can_edit_upload_rules', 'file_services',
                               'file_service_key_set', 'file_service_key_remove', 'file_service_test',
                               'file_worker_claim', 'file_worker_test_done', 'file_worker_problem',
                               'file_worker_pdf_done', 'file_tick', 'file_kick', 'file_has_work',
                               'file_service_json', 'file_service_ready', 'file_services_admin')),
          0, 'no upload pipeline functions are left');
select is((select count(*)::int from public.setting_definitions where key = 'upload_rules'), 0,
          'the upload_rules setting is gone');
select is((select count(*)::int from pg_policies where schemaname = 'storage'
           and policyname in ('lead_files_write', 'lead_files_read')), 0, 'the storage policies are gone');
-- storage tables exist only where Storage is installed
create function pg_temp.bucket_count() returns integer language plpgsql as $f$
declare n integer := 0;
begin
    if to_regclass('storage.buckets') is not null then
        execute 'select count(*)::int from storage.buckets where id = ''lead-files''' into n;
    end if;
    return n;
end $f$;
select is(pg_temp.bucket_count(), 0, 'the lead-files bucket is gone');

select * from finish();
rollback;
