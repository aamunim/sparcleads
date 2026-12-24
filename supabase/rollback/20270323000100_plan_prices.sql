-- Rollback for 20270323000100_plan_prices.sql. Credits that were already given stay; packs are only taken off sale.
update public.plan_versions v set limits = v.limits - 'voice_month', included_credits = '{}'
from public.plans p
where p.id = v.plan_id and v.version = 1
  and (p.key, v.limits -> 'voice_month' ->> 'max', v.included_credits ->> 'sms') in
      (('trial', '30', '50'), ('starter', '60', '300'), ('growth', '300', '1000'), ('pro', '1000', '2500'));
update public.credit_packs set active = false where key in ('sms_500', 'sms_2000', 'sms_10000');
