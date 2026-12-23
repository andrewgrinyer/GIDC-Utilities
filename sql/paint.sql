-- ====================================================================
--  PAINT: use estimator and custom colour forecaster
--  Run this in the Supabase SQL editor. Safe to run twice, and safe in
--  any order with the other files in sql/.
-- ====================================================================
--
--  Andrew, 19 November: a paint tool on the tools site for the shop and
--  administrators. The server reads the production schedule out of
--  Access every hour and counts the doors of each colour to be primed
--  and painted each day. The page works out the gallons, keeps track of
--  what is in stock, and sends an order request to Ashley.
--
--  THE RULES ANDREW GAVE (19 November)
--
--    Every door gets one coat of primer and one coat of paint.
--    A 5 gallon pail of primer primes about 50 doors.
--    A 5 gallon pail of paint paints about 35 doors, custom colours too.
--    Primer is counted on the Scheduled Prime Date, paint on the
--      Scheduled Paint Date.
--    A door line whose colour says primer only gets primer and no paint.
--    Stocked: primer and five colours, Extra White, Pure White,
--      Alabaster, Pearly and Chantilly Lace. Anything else is custom and
--      is bought per job.
--    Stock goes down by itself as scheduled days pass. A physical count
--      replaces whatever the estimate said.
--    Gallons are the unit. An order is in 5 gallon or 1 gallon pails.
--
--  THE TABLES
--
--    paint_colours    primer, the five stocked colours, and one row for
--                     custom colours. Coverage and the warning level
--                     live here, so changing them is an edit on the
--                     page and never a change of code.
--    paint_schedule   what the server sent from Access: per order and
--                     colour, how many doors, and the two dates.
--    paint_counts     physical counts.
--    paint_orders     order requests, and when each arrived.
--
--  WHO MAY
--
--    can_use_paint()  admin and manufacturing, the same people the
--                     tools page calls the shop. An allowlist like every
--                     other helper, so dealers and any role invented
--                     later get nothing.
--
--    The schedule is written only by the paint-sync edge function, with
--    the service key, through paint_schedule_load(). Nobody signed in
--    can change it from a page.
--
--    If email-verification.sql runs after this file, run this file once
--    more so the helper picks up its email rule as well.
-- ====================================================================

do $$
begin
  if to_regclass('public.profiles') is null then
    raise exception 'profiles is not here. This is the wrong project.';
  end if;
end $$;

-- ---------- 1. who may ------------------------------------------------
-- Built the same way as can_see_inventory() in door-inventory.sql: the
-- active column and the email rule are added only if they exist.
do $$
declare act text := '';
begin
  if exists (select 1 from information_schema.columns
              where table_schema = 'public' and table_name = 'profiles'
                and column_name = 'active')
  then act := 'and coalesce(p.active, true)';
  end if;
  if exists (select 1 from pg_proc f join pg_namespace n on n.oid = f.pronamespace
              where n.nspname = 'public' and f.proname = 'email_ok')
  then act := act || ' and public.email_ok()';
  end if;

  execute format($f$
    create or replace function public.can_use_paint()
    returns boolean language sql stable security definer set search_path = public as $b$
      select exists (select 1 from public.profiles p
                      where p.id = auth.uid() %s
                        and p.role in ('admin','manufacturing','painting'));
    $b$ $f$, act);
end $$;

comment on function public.can_use_paint is
  'Who may see and use the paint tool: administrators and the shop '
  '(manufacturing). A list of who may, so dealers and any role invented '
  'later are shut out.';
revoke all on function public.can_use_paint() from public, anon;
grant execute on function public.can_use_paint() to authenticated;

-- ---------- 2. the colours ----------------------------------------------
create table if not exists public.paint_colours (
  name            text primary key,
  kind            text not null,
  doors_per_pail  integer not null,
  warn_gallons    numeric(7,2),
  match_words     text[] not null default '{}',
  sort            integer not null default 100,
  updated_at      timestamptz not null default now(),
  updated_by      text
);
alter table public.paint_colours drop constraint if exists paint_colours_kind_ok;
alter table public.paint_colours add constraint paint_colours_kind_ok
  check (kind in ('primer', 'stock', 'custom', 'other'));
alter table public.paint_colours drop constraint if exists paint_colours_cover_ok;
alter table public.paint_colours add constraint paint_colours_cover_ok
  check (doors_per_pail > 0 and doors_per_pail < 1000
         and (warn_gallons is null or warn_gallons >= 0));

comment on table public.paint_colours is
  'Primer, the stocked colours, and one row standing for every custom '
  'colour. doors_per_pail is doors per 5 gallon pail. match_words are '
  'how a colour typed in Access is recognised: lower case, letters and '
  'digits only, and a colour matches if it contains any of them.';

-- Added once. A second run leaves alone whatever was changed on the
-- page since, coverage and warning levels included.
insert into public.paint_colours (name, kind, doors_per_pail, warn_gallons, match_words, sort) values
  ('Primer',         'primer', 50, 10,   '{}',                                  0),
  ('Extra White',    'stock',  35, 5,    '{extrawhite}',                       10),
  ('Pure White',     'stock',  35, 5,    '{purewhite}',                        20),
  ('Alabaster',      'stock',  35, 5,    '{alabaster}',                        30),
  ('Pearly',         'stock',  35, 5,    '{pearly}',                           40),
  ('Chantilly Lace', 'stock',  35, 5,    '{chantil}',                          50),
  ('Custom',         'custom', 35, null, '{}',                                 90)
on conflict (name) do nothing;

-- Only one primer row and one custom row, whatever is edited later.
create unique index if not exists paint_colours_one_primer on public.paint_colours ((kind)) where kind in ('primer', 'custom');

-- OTHER COLOURS IN STOCK
-- Andrew, 19 November, later: track stock of colours other than the five
-- as well, in their own section, and draw on it when the schedule needs
-- that colour. kind 'other' is such a colour. One is added by the New
-- paint colour button, or by itself when a custom colour is ordered, and
-- removed from the page when it is used up. The five, primer and the
-- Custom row cannot be added or removed from a page.
--
-- Two names that differ only in case, spaces or punctuation are the same
-- colour, so they cannot both be on the list.
create unique index if not exists paint_colours_same_name
  on public.paint_colours (lower(regexp_replace(name, '[^A-Za-z0-9]', '', 'g')));

-- ---------- 3. the schedule from Access ----------------------------------
create table if not exists public.paint_schedule (
  access_order_id integer not null,
  order_no        text,
  job             text,
  colour_raw      text not null default '',
  doors           numeric(8,2) not null,
  prime_on        date,
  paint_on        date,
  pulled_at       timestamptz not null default now(),
  primary key (access_order_id, colour_raw)
);
alter table public.paint_schedule drop constraint if exists paint_schedule_doors_ok;
alter table public.paint_schedule add constraint paint_schedule_doors_ok
  check (doors >= 0 and doors < 10000);
create index if not exists paint_schedule_prime on public.paint_schedule (prime_on);
create index if not exists paint_schedule_paint on public.paint_schedule (paint_on);

comment on table public.paint_schedule is
  'Doors to prime and paint, per Access order and colour as typed in '
  'Access, with the Scheduled Prime Date and Scheduled Paint Date. '
  'Written only by paint_schedule_load(), from the hourly server script. '
  'access_order_id is the Access OrderID, not OrderNo.';

-- What a colour typed in Access is. Lower case, letters and digits only,
-- the same idea as gidc_pnorm(), then checked against each stocked
-- colour's match words, the five first, then the other colours in
-- stock, the longest match winning, so "Oxford White (OC 17)" finds an
-- Oxford White on the shelf.
create or replace function public.paint_colour_of(raw text)
returns text language sql stable set search_path = public as $$
  with n as (select lower(regexp_replace(coalesce(raw, ''), '[^A-Za-z0-9]', '', 'g')) as k)
  select case
    -- Typed in Access to mean not decided yet (probe, 19 November).
    when (select k from n) in ('', 'null', 'tbd', 'na', 'none') then null
    -- "Prime only" and "PRIMER ONLY" are both typed (probe, 19 November).
    when (select k from n) ~ '(primeronly|primedonly|primeonly)' then 'Primer only'
    else coalesce(
      (select c.name from public.paint_colours c, n, unnest(c.match_words) w
        where c.kind in ('stock', 'other') and w <> '' and n.k like '%' || w || '%'
        order by (c.kind = 'stock') desc, length(w) desc, c.sort limit 1),
      btrim(raw))
  end
$$;
comment on function public.paint_colour_of is
  'The colour a door line is, from what was typed in Access: a stocked '
  'colour''s name, Primer only, the typed name for a custom colour, or '
  'null when nothing was typed.';

-- The page reads this. security_invoker, so the rules on the table
-- apply to whoever is reading.
drop view if exists public.paint_schedule_lines;
create view public.paint_schedule_lines with (security_invoker = true) as
  select s.access_order_id, s.order_no, s.job, s.colour_raw, s.doors,
         s.prime_on, s.paint_on, s.pulled_at,
         public.paint_colour_of(s.colour_raw) as colour,
         case
           when public.paint_colour_of(s.colour_raw) is null then 'none'
           when public.paint_colour_of(s.colour_raw) = 'Primer only' then 'primer_only'
           when exists (select 1 from public.paint_colours c
                         where c.kind = 'stock' and c.name = public.paint_colour_of(s.colour_raw)) then 'stock'
           when exists (select 1 from public.paint_colours c
                         where c.kind = 'other' and c.name = public.paint_colour_of(s.colour_raw)) then 'other'
           else 'custom'
         end as kind
    from public.paint_schedule s;

-- THE LOAD
-- Access is the truth for every order it sends, and for every day from
-- keep_before on. Days before that are left as they were, so the use on
-- past days stays put after an order is finished and drops out of
-- Access's window. All in one statement, so a failed load changes nothing.
create or replace function public.paint_schedule_load(p_rows jsonb, p_keep_before date)
returns jsonb language plpgsql security definer set search_path = public as $$
declare removed int; added int;
begin
  if jsonb_typeof(p_rows) <> 'array' then raise exception 'rows must be a list'; end if;

  delete from paint_schedule s
   where greatest(coalesce(s.prime_on, '-infinity'::date), coalesce(s.paint_on, '-infinity'::date)) >= p_keep_before
      or s.access_order_id in (select (r->>'order_id')::int from jsonb_array_elements(p_rows) r);
  get diagnostics removed = row_count;

  insert into paint_schedule (access_order_id, order_no, job, colour_raw, doors, prime_on, paint_on, pulled_at)
  select (r->>'order_id')::int, max(r->>'order_no'), max(r->>'job'), coalesce(btrim(r->>'colour'), ''),
         sum((r->>'doors')::numeric), max((r->>'prime_on')::date), max((r->>'paint_on')::date), now()
    from jsonb_array_elements(p_rows) r
   group by (r->>'order_id')::int, coalesce(btrim(r->>'colour'), '');
  get diagnostics added = row_count;

  return jsonb_build_object('removed', removed, 'added', added);
end $$;
revoke all on function public.paint_schedule_load(jsonb, date) from public, anon, authenticated;
do $$ begin
  execute 'grant execute on function public.paint_schedule_load(jsonb, date) to service_role';
exception when undefined_object then null;
end $$;

-- ---------- 4. counts and orders ------------------------------------------
create table if not exists public.paint_counts (
  id          uuid primary key default gen_random_uuid(),
  colour      text not null references public.paint_colours(name) on update cascade,
  gallons     numeric(8,2) not null,
  counted_on  date not null default current_date,
  note        text,
  created_at  timestamptz not null default now(),
  created_by  text
);
-- A count goes with its colour when an other colour is removed.
alter table public.paint_counts drop constraint if exists paint_counts_colour_fkey;
alter table public.paint_counts add constraint paint_counts_colour_fkey
  foreign key (colour) references public.paint_colours(name) on update cascade on delete cascade;
alter table public.paint_counts drop constraint if exists paint_counts_ok;
alter table public.paint_counts add constraint paint_counts_ok check (gallons >= 0 and gallons < 10000);
comment on table public.paint_counts is
  'Physical counts of primer and the stocked colours, in gallons. A count '
  'is the stock at the end of that day and replaces the estimate.';

create table if not exists public.paint_orders (
  id            uuid primary key default gen_random_uuid(),
  colour        text not null,
  custom        boolean not null default false,
  pails_5       integer not null default 0,
  pails_1       integer not null default 0,
  gallons       numeric(8,2) generated always as (pails_5 * 5 + pails_1) stored,
  for_job       text,
  needed_by     date,
  note          text,
  status        text not null default 'requested',
  requested_at  timestamptz not null default now(),
  requested_by  text,
  emailed_at    timestamptz,
  received_on   date,
  received_by   text
);
alter table public.paint_orders drop constraint if exists paint_orders_ok;
alter table public.paint_orders add constraint paint_orders_ok
  check (btrim(colour) <> '' and pails_5 >= 0 and pails_1 >= 0 and pails_5 + pails_1 > 0
         and pails_5 < 1000 and pails_1 < 1000
         and status in ('requested', 'received', 'cancelled'));
comment on table public.paint_orders is
  'Paint order requests. The page files the row, then the paint-order '
  'edge function emails it to Ashley and stamps emailed_at. A stocked '
  'colour marked received is added to stock on received_on.';
-- Added after the table was first made, so a table from an earlier run
-- of this file gets it too.
alter table public.paint_orders add column if not exists needed_by date;

-- PURCHASE ORDER NUMBERS
-- Andrew, 19 November: every paint order gets a PO number, PD for paint
-- department and five digits, starting at PD00001. Given by the
-- database when the order is saved, so a page cannot choose its own.
-- One more than the highest so far, under a lock, so two orders sent at
-- the same moment never share a number, and an order that is refused
-- (no customer on a custom colour, say) leaves no gap: its number is
-- given back with it. Past 99999 it simply carries on with six digits.
alter table public.paint_orders add column if not exists po_no text;
-- The colour on the shelf an order adds to when it arrives: one of the
-- five, or an other colour. Set by the database.
alter table public.paint_orders add column if not exists stock_colour text;
create or replace function public.paint_next_po()
returns text language plpgsql volatile security definer set search_path = public as $$
declare n bigint;
begin
  perform pg_advisory_xact_lock(hashtext('gidc paint po'));
  select coalesce(max(substring(po_no from 3)::bigint), 0) + 1 into n
    from public.paint_orders where po_no ~ '^PD[0-9]+$';
  return 'PD' || case when n < 100000 then lpad(n::text, 5, '0') else n::text end;
end $$;
revoke all on function public.paint_next_po() from public, anon, authenticated;
-- An order made before this part of the file existed gets a number in
-- the order it was asked for. Nothing that has a number is touched.
do $$
declare r record;
begin
  for r in select id from public.paint_orders where po_no is null order by requested_at, id loop
    update public.paint_orders set po_no = public.paint_next_po() where id = r.id;
  end loop;
end $$;
-- Andrew, 27 November: paint ordered the same day goes on one PO, so a
-- PO number is no longer one order each.
drop index if exists public.paint_orders_po;
create index if not exists paint_orders_po_no on public.paint_orders (po_no);
comment on column public.paint_orders.po_no is
  'Purchase order number, PD and five digits from PD00001. Set by the database. '
  'Every colour ordered the same day (Toronto time) shares one, until that PO is cancelled.';

-- THE CUSTOMER
-- Andrew, 19 November: the customer is required for a custom colour and
-- optional for a stocked one. for_job is that customer (or job).
alter table public.paint_orders drop constraint if exists paint_orders_customer_ok;
alter table public.paint_orders add constraint paint_orders_customer_ok
  check (not custom or btrim(coalesce(for_job, '')) <> '');
comment on column public.paint_orders.for_job is
  'The customer or job. Required for a custom colour, optional for a stocked one.';

-- ---------- 5. who changed it, set by the database ----------------------
create or replace function public.paint_stamp()
returns trigger language plpgsql security definer set search_path = public as $$
declare who text;
begin
  select coalesce(nullif(p.name, ''), p.email) into who
    from public.profiles p where p.id = auth.uid();
  if tg_table_name = 'paint_colours' then
    new.updated_at := now(); new.updated_by := who;
    if tg_op = 'INSERT' then
      new.name := btrim(regexp_replace(coalesce(new.name, ''), '\s+', ' ', 'g'));
      if new.name = '' then raise exception 'A colour needs a name.'; end if;
      -- Recognised in Access by its own name. Coverage as for custom.
      if new.kind = 'other' then
        if coalesce(array_length(new.match_words, 1), 0) = 0 then
          new.match_words := array[lower(regexp_replace(new.name, '[^A-Za-z0-9]', '', 'g'))];
        end if;
        if new.doors_per_pail is null then
          select c.doors_per_pail into new.doors_per_pail from public.paint_colours c where c.kind = 'custom';
          new.doors_per_pail := coalesce(new.doors_per_pail, 35);
        end if;
        new.sort := 200;
      end if;
    else
      -- What a colour is, and its name, stay as they were.
      new.kind := old.kind; new.name := old.name;
    end if;
  elsif tg_table_name = 'paint_counts' then
    if tg_op = 'INSERT' then new.created_at := now(); new.created_by := who; end if;
  elsif tg_table_name = 'paint_orders' then
    if tg_op = 'INSERT' then
      new.requested_at := now(); new.requested_by := who;
      -- the same day's PO if there is one still open, else the next number
      perform pg_advisory_xact_lock(hashtext('gidc paint po'));
      select o.po_no into new.po_no from public.paint_orders o
       where o.status <> 'cancelled' and o.po_no is not null
         and (o.requested_at at time zone 'America/Toronto')::date = (now() at time zone 'America/Toronto')::date
       order by o.requested_at limit 1;
      if new.po_no is null then new.po_no := public.paint_next_po(); end if;
      -- Which colour on the shelf this adds to when it arrives. A custom
      -- colour not on the shelf yet is put there now, with nothing in
      -- stock, so it shows as on order (Andrew, 19 November).
      new.colour := btrim(new.colour);
      if not new.custom then
        new.stock_colour := new.colour;
      else
        new.stock_colour := public.paint_colour_of(new.colour);
        if new.stock_colour is not null and exists (select 1 from public.paint_colours c
                                                     where c.name = new.stock_colour and c.kind = 'stock') then
          new.custom := false;
        elsif new.stock_colour is null or new.stock_colour = 'Primer only'
              or not exists (select 1 from public.paint_colours c where c.name = new.stock_colour) then
          insert into public.paint_colours (name, kind) values (new.colour, 'other')
            on conflict do nothing;
          select c.name into new.stock_colour from public.paint_colours c
           where lower(regexp_replace(c.name, '[^A-Za-z0-9]', '', 'g'))
               = lower(regexp_replace(new.colour, '[^A-Za-z0-9]', '', 'g'));
        end if;
      end if;
      new.for_job := nullif(btrim(coalesce(new.for_job, '')), '');
      new.status := 'requested'; new.emailed_at := null;
      new.received_on := null; new.received_by := null;
    else
      -- What was asked for is a record and stays as it was. Only the
      -- arrival, a cancel and the note may change from a page.
      new.colour := old.colour; new.custom := old.custom;
      new.pails_5 := old.pails_5; new.pails_1 := old.pails_1;
      new.for_job := old.for_job; new.needed_by := old.needed_by;
      new.po_no := old.po_no;
      -- Kept from a page. This file sets it once for older orders.
      if auth.uid() is not null then new.stock_colour := old.stock_colour; end if;
      new.requested_at := old.requested_at;
      new.requested_by := old.requested_by;
      if auth.uid() is not null then new.emailed_at := old.emailed_at; end if;
      if new.status = 'received' and old.status <> 'received' then
        new.received_on := coalesce(new.received_on, current_date); new.received_by := who;
      elsif new.status <> 'received' then
        new.received_on := null; new.received_by := null;
      end if;
    end if;
  end if;
  return new;
end $$;

drop trigger if exists paint_colours_stamp on public.paint_colours;
create trigger paint_colours_stamp before insert or update on public.paint_colours
  for each row execute function public.paint_stamp();
drop trigger if exists paint_counts_stamp on public.paint_counts;
create trigger paint_counts_stamp before insert on public.paint_counts
  for each row execute function public.paint_stamp();
drop trigger if exists paint_orders_stamp on public.paint_orders;
create trigger paint_orders_stamp before insert or update on public.paint_orders
  for each row execute function public.paint_stamp();

-- RECEIVING IN PARTS (Andrew, 27 November): the supplier may ship part of
-- an order. Each delivery is a receipt with its own day, and stock adds
-- each one on the day it came. The order is received once all of it has
-- come; Received on the whole order takes in whatever is still to come.
create table if not exists public.paint_receipts (
  id           uuid primary key default gen_random_uuid(),
  order_id     uuid not null references public.paint_orders(id) on delete cascade,
  pails_5      integer not null default 0,
  pails_1      integer not null default 0,
  gallons      numeric(8,2) generated always as (pails_5 * 5 + pails_1) stored,
  received_on  date not null default current_date,
  received_by  text,
  created_at   timestamptz not null default now()
);
alter table public.paint_receipts drop constraint if exists paint_receipts_ok;
alter table public.paint_receipts add constraint paint_receipts_ok
  check (pails_5 >= 0 and pails_1 >= 0 and pails_5 + pails_1 > 0 and pails_5 < 1000 and pails_1 < 1000);
create index if not exists paint_receipts_order on public.paint_receipts (order_id);
comment on table public.paint_receipts is
  'Each delivery of a paint order, in pails, with the day it came. Stock adds these.';

create or replace function public.paint_receipt_stamp()
returns trigger language plpgsql security definer set search_path = public as $$
declare o public.paint_orders; g5 int; g1 int; who text;
begin
  select * into o from paint_orders where id = new.order_id;
  if current_setting('gidc.receiving', true) is distinct from 'all' then
    if o.status <> 'requested' then raise exception '% % is not on order any more.', o.po_no, o.colour; end if;
    select coalesce(sum(pails_5), 0), coalesce(sum(pails_1), 0) into g5, g1 from paint_receipts where order_id = o.id;
    if new.pails_5 > o.pails_5 - g5 or new.pails_1 > o.pails_1 - g1 then
      raise exception 'Only % x 5 gal and % x 1 gal of % are still to come.', o.pails_5 - g5, o.pails_1 - g1, o.colour;
    end if;
  end if;
  if new.received_on > (now() at time zone 'America/Toronto')::date then
    raise exception 'Pick the day it came, today or earlier.';
  end if;
  select coalesce(nullif(p.name, ''), p.email) into who from profiles p where p.id = auth.uid();
  new.received_by := coalesce(who, new.received_by); new.created_at := now();
  return new;
end $$;

create or replace function public.paint_receipt_after()
returns trigger language plpgsql security definer set search_path = public as $$
declare oid uuid := coalesce(new.order_id, old.order_id); o public.paint_orders; g5 int; g1 int; last date;
begin
  if current_setting('gidc.receiving', true) = 'all' then return null; end if;
  select * into o from paint_orders where id = oid;
  select coalesce(sum(pails_5), 0), coalesce(sum(pails_1), 0), max(received_on) into g5, g1, last
    from paint_receipts where order_id = oid;
  perform set_config('gidc.receiving', 'parts', true);
  if g5 >= o.pails_5 and g1 >= o.pails_1 and o.status = 'requested' then
    update paint_orders set status = 'received', received_on = last where id = oid;
  elsif (g5 < o.pails_5 or g1 < o.pails_1) and o.status = 'received' then
    update paint_orders set status = 'requested' where id = oid;
  end if;
  perform set_config('gidc.receiving', '', true);
  return null;
end $$;

-- Received on the whole order: whatever is still to come arrives that day.
create or replace function public.paint_order_after()
returns trigger language plpgsql security definer set search_path = public as $$
declare g5 int; g1 int;
begin
  if new.status = 'received' and old.status <> 'received'
     and coalesce(current_setting('gidc.receiving', true), '') = '' then
    select coalesce(sum(pails_5), 0), coalesce(sum(pails_1), 0) into g5, g1 from paint_receipts where order_id = new.id;
    if new.pails_5 > g5 or new.pails_1 > g1 then
      perform set_config('gidc.receiving', 'all', true);
      insert into paint_receipts (order_id, pails_5, pails_1, received_on)
      values (new.id, greatest(new.pails_5 - g5, 0), greatest(new.pails_1 - g1, 0), coalesce(new.received_on, current_date));
      perform set_config('gidc.receiving', '', true);
    end if;
  end if;
  return null;
end $$;

drop trigger if exists paint_orders_after on public.paint_orders;
create trigger paint_orders_after after update on public.paint_orders
  for each row execute function public.paint_order_after();
drop trigger if exists paint_receipts_stamp on public.paint_receipts;
create trigger paint_receipts_stamp before insert on public.paint_receipts
  for each row execute function public.paint_receipt_stamp();
drop trigger if exists paint_receipts_after on public.paint_receipts;
create trigger paint_receipts_after after insert or delete on public.paint_receipts
  for each row execute function public.paint_receipt_after();

-- An order received before receipts existed gets one receipt for all of
-- it, on the day it was marked received, so stock reads as before.
do $$
begin
  perform set_config('gidc.receiving', 'all', true);
  insert into public.paint_receipts (order_id, pails_5, pails_1, received_on, received_by)
  select o.id, o.pails_5, o.pails_1, coalesce(o.received_on, o.requested_at::date), o.received_by
    from public.paint_orders o
   where o.status = 'received'
     and not exists (select 1 from public.paint_receipts r where r.order_id = o.id);
  perform set_config('gidc.receiving', '', true);
end $$;

-- ---------- 6. the rules ----------------------------------------------------
alter table public.paint_colours  enable row level security;
alter table public.paint_schedule enable row level security;
alter table public.paint_counts   enable row level security;
alter table public.paint_orders   enable row level security;
alter table public.paint_receipts enable row level security;

drop policy if exists paint_colours_read   on public.paint_colours;
drop policy if exists paint_colours_change on public.paint_colours;
create policy paint_colours_read on public.paint_colours
  for select to authenticated using (public.can_use_paint());
-- Coverage and warning levels may be changed. Only an other colour may
-- be added or removed from a page; the five, primer and Custom stay.
create policy paint_colours_change on public.paint_colours
  for update to authenticated using (public.can_use_paint()) with check (public.can_use_paint());
drop policy if exists paint_colours_add    on public.paint_colours;
drop policy if exists paint_colours_remove on public.paint_colours;
create policy paint_colours_add on public.paint_colours
  for insert to authenticated with check (public.can_use_paint() and kind = 'other');
create policy paint_colours_remove on public.paint_colours
  for delete to authenticated using (public.can_use_paint() and kind = 'other');

drop policy if exists paint_schedule_read on public.paint_schedule;
create policy paint_schedule_read on public.paint_schedule
  for select to authenticated using (public.can_use_paint());

drop policy if exists paint_counts_read   on public.paint_counts;
drop policy if exists paint_counts_add    on public.paint_counts;
drop policy if exists paint_counts_remove on public.paint_counts;
create policy paint_counts_read on public.paint_counts
  for select to authenticated using (public.can_use_paint());
create policy paint_counts_add on public.paint_counts
  for insert to authenticated with check (public.can_use_paint());
-- A count typed wrong can be taken back.
create policy paint_counts_remove on public.paint_counts
  for delete to authenticated using (public.can_use_paint());

drop policy if exists paint_orders_read   on public.paint_orders;
drop policy if exists paint_orders_add    on public.paint_orders;
drop policy if exists paint_orders_change on public.paint_orders;
create policy paint_orders_read on public.paint_orders
  for select to authenticated using (public.can_use_paint());
create policy paint_orders_add on public.paint_orders
  for insert to authenticated with check (public.can_use_paint());
create policy paint_orders_change on public.paint_orders
  for update to authenticated using (public.can_use_paint()) with check (public.can_use_paint());

-- A delivery is typed on the page; one typed wrong can be taken back.
drop policy if exists paint_receipts_read   on public.paint_receipts;
drop policy if exists paint_receipts_add    on public.paint_receipts;
drop policy if exists paint_receipts_remove on public.paint_receipts;
create policy paint_receipts_read on public.paint_receipts
  for select to authenticated using (public.can_use_paint());
create policy paint_receipts_add on public.paint_receipts
  for insert to authenticated with check (public.can_use_paint());
create policy paint_receipts_remove on public.paint_receipts
  for delete to authenticated using (public.can_use_paint());

revoke all on public.paint_colours, public.paint_schedule, public.paint_counts, public.paint_orders
  from anon, public;
revoke all on public.paint_schedule_lines from anon, public;
revoke all on public.paint_receipts from anon, public;
grant select, insert, delete         on public.paint_receipts to authenticated;
grant select, insert, update, delete on public.paint_colours  to authenticated;
grant select                         on public.paint_schedule to authenticated;
grant select                         on public.paint_schedule_lines to authenticated;
grant select, insert, delete         on public.paint_counts   to authenticated;
grant select, insert, update         on public.paint_orders   to authenticated;
revoke execute on function public.paint_colour_of(text) from public, anon;
grant execute on function public.paint_colour_of(text) to authenticated;
do $$ begin
  execute 'grant all on public.paint_colours, public.paint_schedule, public.paint_counts, public.paint_orders to service_role';
  execute 'grant select on public.paint_schedule_lines to service_role';
  execute 'grant all on public.paint_receipts to service_role';
  execute 'grant execute on function public.paint_colour_of(text) to service_role';
exception when undefined_object then null;
end $$;

-- ---------- 7. orders made before other colours were tracked -----------
-- Each gets the colour on the shelf it adds to, and a custom colour
-- ordered before now is put on the shelf too, as the page now does.
do $$
declare r record; got text;
begin
  for r in select id, colour, custom from public.paint_orders where stock_colour is null loop
    got := case when r.custom then public.paint_colour_of(r.colour) else r.colour end;
    if r.custom and (got is null or got = 'Primer only'
                     or not exists (select 1 from public.paint_colours c where c.name = got)) then
      insert into public.paint_colours (name, kind) values (btrim(r.colour), 'other') on conflict do nothing;
      select c.name into got from public.paint_colours c
       where lower(regexp_replace(c.name, '[^A-Za-z0-9]', '', 'g'))
           = lower(regexp_replace(r.colour, '[^A-Za-z0-9]', '', 'g'));
    end if;
    update public.paint_orders set stock_colour = got where id = r.id;
  end loop;
end $$;

notify pgrst, 'reload schema';
