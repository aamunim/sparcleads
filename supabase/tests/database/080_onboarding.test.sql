-- Onboarding (spec §1.30, §0.13.8): self-serve creation, wizard steps, packs, checklist.
begin;
create extension if not exists pgtap with schema extensions;
select plan(19);

insert into auth.users (id, email, email_confirmed_at) values
    ('d0000000-0000-4000-8000-00000000000d', 'dina@test.invalid', now()),
    ('e0000000-0000-4000-8000-00000000000e', 'unconfirmed@test.invalid', null);

select set_config('request.jwt.claims',
    '{"sub": "d0000000-0000-4000-8000-00000000000d", "session_id": "5e550000-0000-4000-8000-00000000000d", "role": "authenticated"}', true);
set local role authenticated;
select throws_ok($$select public.create_institution('Bright Coaching', 'bright-coaching', '01300000001', '2026-12')$$,
    '42501', null, 'self-serve sign-up is off by default');

reset role;
update public.platform_config set value = 'true' where key = 'self_serve_signup';
set local role authenticated;
select throws_ok($$select public.create_institution('Bright Coaching', 'bright-coaching', '01300000001', '')$$,
    '22023', null, 'the Terms must be accepted');
select throws_ok($$select public.create_institution('Bright Coaching', 'bright-coaching', '12345', '2026-12')$$,
    '22023', null, 'the phone must be a mobile or landline');
select ok(public.slug_available('bright-coaching'), 'the address is free');
select lives_ok($$select public.create_institution('Bright Coaching', 'bright-coaching', '+880 1300-000001', '2026-12')$$,
    'a confirmed account creates an institution');
select ok(not public.slug_available('bright-coaching'), 'then the address is taken');
reset role;
select is((select status from public.institutions where slug = 'bright-coaching'), 'trial', 'it starts in trial');
select ok((select trial_ends_at between now() + interval '13 days' and now() + interval '15 days'
           from public.institutions where slug = 'bright-coaching'), 'for 14 days');
select is((select account_owner_id from public.institutions where slug = 'bright-coaching'),
    'd0000000-0000-4000-8000-00000000000d'::uuid, 'the creator is the account owner');
select is((select count(*)::int from public.legal_acceptances where user_id = 'd0000000-0000-4000-8000-00000000000d'), 2,
    'Terms and DPA acceptance are recorded');

-- The wizard
insert into public.session_context (session_id, user_id, institution_id)
select '5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', id
from public.institutions where slug = 'bright-coaching';
set local role authenticated;
select throws_ok($$select public.onboarding_save_step('profile', '{"name_en": "Bright Coaching", "phone": "abc"}')$$,
    '22023', null, 'a bad phone stays on the step');
select lives_ok($$select public.onboarding_save_step('profile',
    '{"name_en": "Bright Coaching Centre", "phone": "02-9876543", "short_name": "BCC", "brand_color": "#1D3FA8"}')$$,
    'the profile step saves');
select is((select phone from public.institutions where slug = 'bright-coaching'), '029876543', 'landlines are kept as digits');
select is((public.get_settings() -> 'branding' -> 'value' ->> 'short_name'), 'BCC', 'the short name goes to branding');
select throws_ok($$select public.apply_pack('main', 'coaching', true)$$, '22023', null, 'a pack needs the type first');
select lives_ok($$select public.onboarding_save_step('types', '{"levels": [{"key": "main", "type": "coaching", "name": "Coaching", "pack_id": "coaching"}]}')$$,
    'the type step applies the coaching pack');
select is((select pack_id || ' ' || pack_version from public.institution_levels where key = 'main'), 'coaching 0.1.0',
    'the level records the pack and its version');
select is((public.apply_pack('main', 'coaching', false)) ->> 'already_applied', 'true', 'applying the same pack again changes nothing');
select is((public.onboarding_checklist() ->> 'total')::int, 11, 'the checklist has 11 items');

select * from finish();
rollback;
