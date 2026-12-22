-- reversible: cards go back to course and source, WhatsApp and Call; saved designs are lost
drop function if exists public.lead_card_facts(uuid[]);
delete from public.app_settings where key = 'lead_card_design';
delete from public.setting_definitions where key = 'lead_card_design';
