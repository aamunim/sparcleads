-- Rollback of 20270111000100_payments_export.sql: no payments export.

drop function public.collection_payments(date, date);
drop function private.export_payment_defs(uuid);
