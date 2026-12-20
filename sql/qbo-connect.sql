-- =====================================================================
--  GIDC · QuickBooks Online connection (20 Dec 2026)
--
--  SAFE TO RUN TWICE. Every table, policy and function is created with
--  "if not exists", "create or replace" or drop and create.
--  Needs is_admin() from the login files.
--
--  Andrew, 20 Dec 2026: invoices go straight into QuickBooks Online
--  (retail when sold, dealers from the pallet). This file is step one:
--  where the QuickBooks sign in is kept, and the scan of the company that
--  tells us how customers, projects, products and tax codes are set up.
--
--  The tokens are read and written ONLY by the edge function qbocallback
--  with the service role. No policy lets a signed in person read them; an
--  administrator sees only whether QuickBooks is connected, through
--  qbo_status().
-- =====================================================================

create table if not exists public.qbo_connection (
  env            text primary key check (env in ('sandbox','production')),
  realm_id       text not null,
  company_name   text,
  access_token   text not null,
  refresh_token  text not null,
  access_expires timestamptz not null,
  refresh_expires timestamptz,
  connected_by   uuid,
  connected_at   timestamptz not null default now(),
  refreshed_at   timestamptz not null default now()
);
alter table public.qbo_connection enable row level security;
revoke all on public.qbo_connection from anon, authenticated;

-- One use sign in tickets, so the answer that comes back from Intuit is ours.
create table if not exists public.qbo_oauth_state (
  state      text primary key,
  user_id    uuid not null,
  env        text not null,
  return_to  text,
  created_at timestamptz not null default now()
);
alter table public.qbo_oauth_state enable row level security;
revoke all on public.qbo_oauth_state from anon, authenticated;

-- What the scan found, newest first, kept so we can compare later.
create table if not exists public.qbo_scan (
  id         bigint generated always as identity primary key,
  env        text not null,
  realm_id   text not null,
  scanned_at timestamptz not null default now(),
  scanned_by uuid,
  result     jsonb not null
);
alter table public.qbo_scan enable row level security;
revoke all on public.qbo_scan from anon, authenticated;
grant select on public.qbo_scan to authenticated;
drop policy if exists qbo_scan_admin_read on public.qbo_scan;
create policy qbo_scan_admin_read on public.qbo_scan
  for select to authenticated using (public.is_admin());

-- Connected or not, without the tokens. Administrators only.
create or replace function public.qbo_status()
returns table(env text, company_name text, realm_id text, connected_at timestamptz,
              refreshed_at timestamptz, refresh_expires timestamptz)
language sql stable security definer set search_path = public as $$
  select c.env, c.company_name, c.realm_id, c.connected_at, c.refreshed_at, c.refresh_expires
    from public.qbo_connection c
   where public.is_admin();
$$;
revoke all on function public.qbo_status() from public, anon;
grant execute on function public.qbo_status() to authenticated;
