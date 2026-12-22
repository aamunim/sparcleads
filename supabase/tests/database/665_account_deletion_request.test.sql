-- Deletion without signing in (D300): anyone may ask, platform.delete decides, the account closes as
-- delete_my_account would close it.
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'owner@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'staff@test.invalid');
update public.profiles set full_name = 'Asha', phone = '01300000131' where id = 'a0000000-0000-4000-8000-00000000000a';
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'owner');
insert into public.platform_admins (user_id, role, full_name) values
    ('c0000000-0000-4000-8000-00000000000c', 'owner', 'Staff');
insert into public.leads (id, institution_id, name, phone, stage_id, assigned_to) values
    ('1ead0000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Rahim Uddin', '01300000132',
     (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new'),
     'a0000000-0000-4000-8000-00000000000a');
create temp table k (name text primary key, id uuid);
grant all on k to authenticated;

-- the public form, not signed in
set local role anon;
select throws_ok($$select public.request_account_deletion('', '01300000131')$$, '22023', null, 'a name is needed');
select ok(public.request_account_deletion('Asha', '01300000131', 'lost my phone'), 'anyone can ask');
select ok(public.request_account_deletion('Owner', 'OWNER@test.invalid'), 'by email too');
select ok(public.request_account_deletion('Nobody', 'nobody@test.invalid'), 'an unknown contact gets the same answer');
select ok(public.request_account_deletion('Asha', '01300000131'), 'a second try');
select ok(public.request_account_deletion('Asha', '01300000131'), 'a third try');
select throws_ok($$select public.request_account_deletion('Asha', '01300000131')$$, '54000', null, 'three a day per contact');
select throws_ok($$select public.platform_account_deletions()$$, '42501', null, 'the public cannot read requests');
reset role;
insert into k select 'asha', id from public.account_deletion_requests where name = 'Asha' and note is not null;
insert into k select 'owner', id from public.account_deletion_requests where name = 'Owner';

select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal2"}', true);
set local role authenticated;
select is((select r -> 'account' ->> 'email' from jsonb_array_elements(public.platform_account_deletions()) r
           where r ->> 'id' = (select id from k where name = 'asha')::text), 'asha@test.invalid', 'matched by phone');
select throws_ok(format($$select public.platform_account_deletion_decide(%L, true)$$, (select id from k where name = 'asha')),
    '22023', null, 'deleting needs a note about the check');
select throws_ok(format($$select public.platform_account_deletion_decide(%L, true, 'called back')$$,
    (select id from k where name = 'owner')), '55000', null, 'the only Owner is refused');
select lives_ok(format($$select public.platform_account_deletion_decide(%L, true, 'called back')$$,
    (select id from k where name = 'asha')), 'the account is deleted');
reset role;
select is((select full_name from public.profiles where id = 'a0000000-0000-4000-8000-00000000000a'), 'Deleted user',
    'the profile is emptied');
select is((select assigned_to from public.leads where id = '1ead0000-0000-4000-8000-000000000001'), null,
    'the leads are unassigned');

select * from finish();
rollback;
