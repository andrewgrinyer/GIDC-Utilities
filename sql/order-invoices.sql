-- =====================================================================
--  GIDC · QuickBooks invoice PDFs into the customer's order folder
--         (Andrew 24 Dec 2026)
--
--  SAFE TO RUN TWICE. Every table, column and policy is created with
--  "if not exists" or drop and create; the bucket insert does nothing
--  when the bucket is there.
--
--  Andrew: "build the auto invoice saving into the qb now. Need a naming
--  process so you can find that invoice when you need it in the installer
--  app." Every GIDC retail (CAD) invoice in the real books, including ones
--  the office made by hand, is matched to its Access order and its PDF, as
--  QuickBooks prints it, is kept:
--    * in the private Storage bucket order-invoices (the installer app reads
--      it from there through its own function, with a short signed link);
--    * in the customer's order folder on SVR-GDDC, named
--      "Invoice <QuickBooks number> - <Access order number> <Last name>.pdf",
--      copied there by the server program gidc-invoice-files.ps1.
--  The app finds an invoice by access_order_id, never by its file name.
--  Saved again whenever QuickBooks changes the invoice (a payment changes the
--  balance) and early on the install morning for that day's installs.
--  An invoice that does not match exactly one Access order is kept with
--  access_order_id empty and match_note saying why, never guessed.
--
--  Only the qbocallback function (service role) writes here. RLS on, no
--  grants to anon or authenticated: the installer app reads through its own
--  security definer functions after checking the person may open the job.
-- =====================================================================

create table if not exists public.order_invoices (
  qbo_id           text primary key,
  access_order_id  integer,
  order_no         text,
  qbo_number       text,
  customer         text,
  first_name       text,
  last_name        text,
  sold_on          date,
  total            numeric,
  balance          numeric,
  qbo_updated      timestamptz,
  file_name        text,
  storage_path     text,
  saved_at         timestamptz,
  folder_path      text,
  filed_at         timestamptz,
  file_problem     text,
  match_note       text
);
alter table public.order_invoices add column if not exists match_note   text;
alter table public.order_invoices add column if not exists file_problem text;
create index if not exists order_invoices_order on public.order_invoices (access_order_id);
create index if not exists order_invoices_to_file on public.order_invoices (saved_at) where filed_at is null;
alter table public.order_invoices enable row level security;
revoke all on public.order_invoices from anon, authenticated;

-- where each run left off, and whether the install morning refresh ran today
create table if not exists public.qbo_pdf_state (
  env           text primary key check (env in ('sandbox','production')),
  cursor_at     timestamptz,
  morning_done  date,
  last_run      timestamptz,
  last_result   jsonb
);
alter table public.qbo_pdf_state enable row level security;
revoke all on public.qbo_pdf_state from anon, authenticated;

-- invoices dated on or after this day are kept (the older ones are paid and filed)
alter table public.qbo_settings add column if not exists pdf_from date;
update public.qbo_settings set pdf_from = date '2026-11-01' where pdf_from is null;

insert into storage.buckets (id, name, public)
  values ('order-invoices', 'order-invoices', false)
  on conflict (id) do nothing;
