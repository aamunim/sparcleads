-- Calls the API runs read-only must not write; "mine" of a template is never null (D391).
begin;
create extension if not exists pgtap with schema extensions;
select plan(3);

-- every function that writes or locks rows itself, then whatever calls one of those
create temp table fn as
    select p.oid, n.nspname || '.' || p.proname as name, p.provolatile as vol, regexp_replace(p.prosrc, '--[^\n]*', '', 'g') as src
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'private') and p.prokind = 'f';
create temp table writer as
    with recursive w as (
        select oid, name, vol from fn
        where src ~* '\m(insert\s+into|delete\s+from)\M'
            or src ~* '\mupdate\s+(only\s+)?[a-z_."]+\s+(as\s+)?([a-z_]+\s+)?set\M'
            or src ~* '\mfor\s+(no\s+key\s+)?(update|share)\M'
            or src ~* '\m(set_config|nextval)\s*\('
        union
        select f.oid, f.name, f.vol from fn f join w on f.src ~ ('\m' || replace(w.name, '.', '\.') || '\s*\(')
    )
    select * from w;
select ok((select count(*) from writer) > 100, 'the scan finds the functions that write');
select is((select string_agg(name, ', ' order by name) from writer where vol <> 'v'), null,
    'no function that writes is marked stable (the API would run it read-only)');

insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
select is((select count(*)::int from public.message_templates t
        where t.is_shared and t.owner_id is null and private.template_row(t) -> 'mine' is distinct from 'false'::jsonb), 0,
    'a template of the institution is not mine, never null');

select * from finish();
rollback;
