-- The owner's prices (D376): SMS credits and transcript minutes in the four plans, and three SMS packs.
-- Only a plan nobody has changed in the console yet is touched: still its first version, with the seeded prices.
with x(k, m, y, sms, voice) as (values
    ('trial', 0, 0, 50, 30),
    ('starter', 1500, 15000, 300, 60),
    ('growth', 3500, 35000, 1000, 300),
    ('pro', 7500, 75000, 2500, 1000)
), done as (
    update public.plan_versions v
    set limits = v.limits || jsonb_build_object('voice_month', jsonb_build_object('max', x.voice, 'mode', 'hard')),
        included_credits = jsonb_build_object('sms', x.sms)
    from x join public.plans p on p.key = x.k
    where v.plan_id = p.id and v.version = 1 and v.price_monthly_bdt = x.m and v.price_yearly_bdt = x.y
      and v.included_credits = '{}' and not v.limits ? 'voice_month'
      and not exists (select 1 from public.plan_versions n where n.plan_id = p.id and n.version > 1)
    returning p.key, v.limits, v.included_credits
)
insert into public.platform_audit (actor_id, action, reason, after)
select null, 'plan.credits', 'D376', jsonb_build_object('plan', key, 'credits', included_credits, 'limits', limits) from done;

insert into public.credit_packs (key, kind, credits, price_bdt, name_en, name_bn, sort) values
    ('sms_500', 'sms', 500, 300, '500 SMS', '৫০০ SMS', 10),
    ('sms_2000', 'sms', 2000, 1100, '2,000 SMS', '২,০০০ SMS', 20),
    ('sms_10000', 'sms', 10000, 5000, '10,000 SMS', '১০,০০০ SMS', 30)
on conflict (key) do nothing;
