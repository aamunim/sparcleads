-- Rollback of 20261205001100_referrals.sql (6-A referrers, referral inbox and rewards).
drop trigger if exists leads_9_referral_reward on public.leads;
drop trigger if exists roles_referrals_default on public.roles;
drop function if exists public.referrals_access(), public.referrers_list(jsonb), public.referrer_get(uuid),
    public.referrer_save(uuid, jsonb), public.referrer_delete(uuid[], boolean), public.referrer_note(uuid, text),
    public.referrers_find(text), public.referral_add(uuid, jsonb), public.referral_inbox(text, integer),
    public.referral_import(uuid, uuid[], uuid), public.referral_credit(uuid, boolean), public.referral_reject(uuid, text, boolean),
    public.lead_referrer(uuid), public.set_lead_referrer(uuid, uuid), public.referral_reward_set(uuid, text, text, text),
    public.referrer_thanks(uuid, uuid, boolean), public.referrers_top(date, date, integer),
    public.referrers_from_admitted(uuid, uuid, boolean), public.referrers_import(jsonb, uuid, boolean),
    public.referrer_duplicates(), public.referrer_merge(uuid, uuid);
drop function if exists private.leads_referral_reward(), private.referral_on_unconfirmed(uuid, uuid),
    private.referral_on_confirmed(uuid), private.referrer_check_tiers(uuid), private.referrer_admitted(uuid),
    private.referral_confirmed(public.leads), private.lead_set_referrer(uuid, uuid), private.referral_take(uuid),
    private.referral_lead_hint(uuid, text), private.referral_managers(uuid), private.referrer_log(uuid, text, text, jsonb),
    private.roles_referrals_default();
alter table public.leads drop column if exists referred_by_referrer_id;
drop table if exists public.referrer_events, public.referral_rewards, public.referrals;
drop trigger if exists referrers_before_write on public.referrers;
drop table if exists public.referrers;
drop function if exists private.referrers_before_write(), private.ref_code_new();
-- policies reference this, so it goes after the tables
drop function if exists private.referrals_can(text);
delete from public.setting_definitions where key = 'referrals';
update public.roles set permissions = array(select p from unnest(permissions) p
    where p not in ('referrals.view', 'referrals.manage', 'referrals.rewards'));
delete from public.permissions where key in ('referrals.view', 'referrals.manage', 'referrals.rewards');
