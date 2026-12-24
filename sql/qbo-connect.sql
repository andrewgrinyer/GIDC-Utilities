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

-- ---------- Step two (20 Dec 2026): dealer invoices straight in --------
-- What QuickBooks made for each dealer invoice. qbo_id already exists from
-- dealer-invoicing.sql; these say where and when, or why it failed.
do $$ begin
  if to_regclass('public.dealer_invoices') is not null then
    alter table public.dealer_invoices add column if not exists qbo_env text;
    alter table public.dealer_invoices add column if not exists qbo_doc text;
    alter table public.dealer_invoices add column if not exists qbo_customer_ref text;
    alter table public.dealer_invoices add column if not exists qbo_project text;
    alter table public.dealer_invoices add column if not exists qbo_sent_at timestamptz;
    alter table public.dealer_invoices add column if not exists qbo_error text;
  end if;
end $$;

-- Sample runs against the TEST company only: what was sent, what came back,
-- and the invoice as QuickBooks prints it (PDF, base64).
create table if not exists public.qbo_test_runs (
  id         bigint generated always as identity primary key,
  env        text not null,
  kind       text not null,
  ran_at     timestamptz not null default now(),
  ran_by     uuid,
  source     jsonb,
  sent       jsonb,
  result     jsonb,
  pdf_b64    text,
  error      text
);
alter table public.qbo_test_runs enable row level security;
revoke all on public.qbo_test_runs from anon, authenticated;
grant select on public.qbo_test_runs to authenticated;
drop policy if exists qbo_test_runs_admin_read on public.qbo_test_runs;
create policy qbo_test_runs_admin_read on public.qbo_test_runs
  for select to authenticated using (public.is_admin());

-- Step three (Andrew 21 Dec 2026): retail invoices, one per sold job, and the
-- hand over to projects. No projects are made by the tool (Intuit does not
-- allow it at this app's tier): the office makes the project by hand and the
-- tool moves the invoice onto it when it sees it (project_ref, moved_at).
create table if not exists public.qbo_retail_invoices (
  id            bigint generated always as identity primary key,
  env           text not null check (env in ('sandbox','production')),
  job_id        text not null,
  order_no      text,
  qbo_id        text,
  doc           text,
  customer_ref  text,
  customer_name text,
  project_name  text,
  project_ref   text,
  moved_at      timestamptz,
  total         numeric,
  invoice       jsonb,
  sent_by       uuid,
  created_at    timestamptz not null default now(),
  error         text,
  unique (env, job_id)
);
alter table public.qbo_retail_invoices enable row level security;
revoke all on public.qbo_retail_invoices from anon, authenticated;
grant select on public.qbo_retail_invoices to authenticated;
drop policy if exists qbo_retail_invoices_admin_read on public.qbo_retail_invoices;
create policy qbo_retail_invoices_admin_read on public.qbo_retail_invoices
  for select to authenticated using (public.is_admin());

do $$
begin
  if to_regclass('public.dealer_invoices') is not null then
    alter table public.dealer_invoices add column if not exists qbo_project_ref text;
    alter table public.dealer_invoices add column if not exists qbo_moved_at timestamptz;
  end if;
end $$;

-- When retail invoices go in by themselves: jobs sold on or after retail_from,
-- while retail_auto is on. The TEST company starts on (from 21 Dec 2026); the
-- real books start off until Andrew switches them on.
create table if not exists public.qbo_settings (
  env          text primary key check (env in ('sandbox','production')),
  retail_auto  boolean not null default false,
  retail_from  date,
  updated_at   timestamptz not null default now()
);
alter table public.qbo_settings enable row level security;
revoke all on public.qbo_settings from anon, authenticated;
grant select on public.qbo_settings to authenticated;
drop policy if exists qbo_settings_admin_read on public.qbo_settings;
create policy qbo_settings_admin_read on public.qbo_settings
  for select to authenticated using (public.is_admin());
insert into public.qbo_settings (env, retail_auto, retail_from) values ('sandbox', true, date '2026-12-21')
  on conflict (env) do nothing;
insert into public.qbo_settings (env, retail_auto, retail_from) values ('production', false, null)
  on conflict (env) do nothing;

-- Step four (Andrew 21 Dec 2026, "build this out in full"): a change order
-- that moves the price puts the invoice to the new contract (adjust_*; paid
-- invoices are only noted for the office), and the due date follows the
-- install day once one is booked in Access (due_on, install_on).
alter table public.qbo_retail_invoices add column if not exists due_on      date;
alter table public.qbo_retail_invoices add column if not exists install_on  date;
alter table public.qbo_retail_invoices add column if not exists adjust_fp   text;
alter table public.qbo_retail_invoices add column if not exists adjust_note text;
alter table public.qbo_retail_invoices add column if not exists adjusted_at timestamptz;

-- Step five (Andrew 21 Dec 2026): retail and dealer invoices share ONE run of
-- numbers in the real books ("dealer invoice numbers should follow in
-- succession with the retail invoices"). Each invoice takes the next number
-- after the highest in QuickBooks, claimed here under a row lock so two made
-- at the same moment never get the same number. Server (service role) only.
create table if not exists public.qbo_numbers (
  env      text primary key check (env in ('sandbox','production')),
  last_no  bigint not null default 0,
  updated_at timestamptz not null default now()
);
alter table public.qbo_numbers enable row level security;
revoke all on public.qbo_numbers from anon, authenticated;

create or replace function public.qbo_claim_numbers(p_env text, p_floor bigint, p_count int default 1)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_start bigint;
begin
  if p_env not in ('sandbox','production') or coalesce(p_count, 0) < 1 or p_count > 50 then
    raise exception 'bad claim';
  end if;
  insert into public.qbo_numbers (env, last_no) values (p_env, 0) on conflict (env) do nothing;
  select greatest(last_no + 1, coalesce(p_floor, 1)) into v_start
    from public.qbo_numbers where env = p_env for update;
  update public.qbo_numbers set last_no = v_start + p_count - 1, updated_at = now() where env = p_env;
  return v_start;
end $$;
revoke all on function public.qbo_claim_numbers(text, bigint, int) from public, anon, authenticated;
grant execute on function public.qbo_claim_numbers(text, bigint, int) to service_role;
