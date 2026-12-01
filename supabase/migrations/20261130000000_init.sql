-- 1-A: foundation schemas. Tables arrive in 1-B.
-- Rule (§0.12.2): once applied to staging, this file is never edited; changes go in a new migration.

create extension if not exists pgcrypto with schema extensions;

-- Internal helpers that clients must never call directly.
create schema if not exists private;
revoke all on schema private from public;
revoke all on schema private from anon, authenticated;

comment on schema private is 'Internal functions and tables; not exposed through the API.';
