-- Undoes 20270331000100_wa_open_counts.sql. The opens themselves stay.
drop function public.my_wa_today();
drop function public.wa_opens_report(date, date, uuid);
