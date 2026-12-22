-- Undo D326. Leads that came from a sheet stay; the list of sheets is lost.
do $$
begin
    if to_regnamespace('cron') is not null and exists (select 1 from cron.job where jobname = 'google-sheets') then
        perform cron.unschedule('google-sheets');
    end if;
end
$$;

drop function public.sheet_done(uuid, integer, integer, boolean, text);
drop function public.sheet_columns_of(uuid);
drop function public.sheet_rows_out(uuid, integer);
drop function public.sheet_rows_in(uuid, jsonb, jsonb);
drop function public.sheet_opened(uuid, text, text[], text, jsonb);
drop function private.sheet_set_headers(uuid, jsonb);
drop function public.sheets_claim(text);
drop function private.sheet_guess(text);
drop function public.sheet_do(uuid, text);
drop function public.sheet_save(uuid, jsonb);
drop function public.sheet_add(text, text);
drop function public.sheets_get();
drop function private.sheet_admin(text);
drop function private.sheets_kick(boolean);
drop function private.sheet_due();
drop function private.sheet_columns();
drop table private.sheet_rows;
drop table private.sheet_links;
drop table private.sheets_account;
