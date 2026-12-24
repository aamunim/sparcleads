begin;
select plan(4);

select is((select string_agg(concat_ws(' ', p.key, v.price_monthly_bdt::int, v.price_yearly_bdt::int, v.included_credits ->> 'sms',
                                        v.limits -> 'voice_month' ->> 'max'), ', ' order by p.sort)
           from public.plans p join public.plan_versions v on v.plan_id = p.id and v.version = 1 where p.key <> 'enterprise'),
          'trial 0 0 50 30, starter 1500 15000 300 60, growth 3500 35000 1000 300, pro 7500 75000 2500 1000', 'the owner''s prices');
select is((select v.limits -> 'members' ->> 'max' from public.plans p join public.plan_versions v on v.plan_id = p.id and v.version = 1
           where p.key = 'growth'), '15', 'the other limits stay');
select is((select v.included_credits || v.limits from public.plans p join public.plan_versions v on v.plan_id = p.id and v.version = 1
           where p.key = 'enterprise'), '{}', 'enterprise is agreed one by one');
select is((select string_agg(credits || ' ' || price_bdt::int, ', ' order by sort) from public.credit_packs where active),
          '500 300, 2000 1100, 10000 5000', 'three SMS packs are for sale');

select * from finish();
rollback;
