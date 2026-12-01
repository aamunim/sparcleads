create table public.leads (id uuid primary key, institution_id uuid not null, phone text, unique (phone));
create table public.plans (id uuid primary key);
create unique index leads_phone on public.leads (phone);
create index x on public.leads (id) where created_at > now();
create function f() returns int language sql security definer as $$ select 1 $$;
create policy "read" on public.leads for select using (true);
create trigger t after insert on public.leads for each statement execute function f();
