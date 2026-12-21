-- The public opt-out page (D294): what the link shows, and which channels a stop covers.
begin;
create extension if not exists pgtap with schema extensions;
select plan(10);

insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
create temp table pts as select
    private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01300000123') as phone,
    private.contact_point('11111111-1111-4111-8111-111111111111', 'wa', '01300000123') as wa,
    private.contact_point('11111111-1111-4111-8111-111111111111', 'email', 'Rahim@Example.com') as email;
select set_config('t.phone', (select optout_token from public.contact_points where id = (select phone from pts)), true),
    set_config('t.email', (select optout_token from public.contact_points where id = (select email from pts)), true);

set local role anon;

select is(public.optout_page(current_setting('t.phone')) - 'slug',
    '{"institution": "Test One", "kind": "phone", "masked": "••••••••123", "status": null}'::jsonb,
    'a number link shows the institution and the masked number');
select is(public.optout_page(current_setting('t.email')) ->> 'masked', 'r•••@example.com', 'an email link masks the email');
select is(public.optout_page('nope-nope-nope'), null, 'an unknown token shows nothing');

select ok(public.optout_page_submit(current_setting('t.email'), false), 'an email stop is taken');
reset role;
select is(private.consent_status((select email from pts), 'email'), 'opted_out', 'it stops email');
select is(private.consent_status((select email from pts), 'sms'), 'unknown', 'not SMS');

set local role anon;
select ok(public.optout_page_submit(current_setting('t.phone'), true), 'a stop-all on a number is taken');
select is(public.optout_page(current_setting('t.phone')) ->> 'status', 'opted_out_all', 'the page then shows it stopped');
reset role;
select is((select array_agg(channel || '=' || status order by channel) from public.contact_consent where contact_point_id = (select phone from pts)),
    array['sms=opted_out_all', 'whatsapp=opted_out_all'], 'it stops SMS and WhatsApp on the number');
select is(private.consent_status((select wa from pts), 'whatsapp'), 'opted_out_all', 'and on its WhatsApp contact');

select * from finish();
rollback;
