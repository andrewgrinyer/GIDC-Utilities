-- ====================================================================
--  PRLD ROBOT (16 Dec 2026)
--  Run in the Supabase SQL editor after final-measure.sql.
--  SAFE TO RUN TWICE: it creates its table only if missing and replaces
--  only its own functions. No order, job or login is changed by running it.
-- ====================================================================
--
--  Andrew, 16 Dec 2026: a program on the server (SVR-GDDC) takes the
--  PRLD file that came back from the Proliner, files it in the customer's
--  order folder (Customer Orders, sale year, sale month, customer), opens
--  it in Prodim Factory Door Pro and saves the XML back into that folder.
--    Stage 1, Grinyer orders: the PRLD sent from Final Measure. The XML
--      is attached to the portal order as its Proliner file.
--    Stage 2, when an order reaches Doors Ordered: the same PRLD again, a
--      PDF of each door and the final XML into the order folder, ready for
--      the cut files.
--  The XML that Final Measure itself makes is only for loading into the
--  Proliner and never goes on the order.
--
--  The server talks to the edge function prld-robot (supabase/functions),
--  which uses the service role. This table is its diary: one row per try.
--  Nobody reads it directly (RLS on, no policies). Final Measure and the
--  portal read a short summary through gidc_prld_robot_status().
-- ====================================================================

create table if not exists public.prld_robot_runs (
  id         bigserial primary key,
  order_id   uuid not null,
  stage      smallint not null check (stage in (1, 2)),
  prld_path  text,
  ok         boolean not null default false,
  message    text,
  folder     text,
  project    text,
  xml_path   text,
  pdfs       integer,
  at         timestamptz not null default now()
);
create index if not exists prld_robot_runs_order on public.prld_robot_runs (order_id, stage, at desc);
-- Andrew 24 Dec 2026: the Final Measure PRLD (stage 1) makes DRAFT door
-- drawings for the tech to go over with the customer, and no XML. Each run
-- keeps its drafts here: [{door, name, path}] in the order-files bucket.
alter table public.prld_robot_runs add column if not exists drafts jsonb;
alter table public.prld_robot_runs enable row level security;
revoke all on table public.prld_robot_runs from public, anon, authenticated;

-- Who may see the robot's progress on an order: administrators, and the
-- Final Measure people on the orders Final Measure may open. An allowlist.
create or replace function public.can_see_prld_robot(p_order uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.is_admin()
      or (public.can_final_measure()
          and exists (select 1 from public.measurement_portal_orders m where m.order_id = p_order))
$$;
revoke all on function public.can_see_prld_robot(uuid) from public, anon;
grant execute on function public.can_see_prld_robot(uuid) to authenticated;

-- The newest PRLD on the order, and the last try of each stage.
create or replace function public.gidc_prld_robot_status(p_order uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  prld jsonb;
  s1 jsonb;
  s2 jsonb;
begin
  if not public.can_see_prld_robot(p_order) then
    raise exception 'Not allowed';
  end if;
  select f into prld
    from public.dealer_orders d, jsonb_array_elements(coalesce(d.files, '[]'::jsonb)) f
   where d.id = p_order and f ->> 'kind' = 'prld'
   order by f ->> 'at' desc nulls last limit 1;
  select to_jsonb(r) - 'id' into s1 from public.prld_robot_runs r
   where r.order_id = p_order and r.stage = 1 order by r.at desc limit 1;
  select to_jsonb(r) - 'id' into s2 from public.prld_robot_runs r
   where r.order_id = p_order and r.stage = 2 order by r.at desc limit 1;
  return jsonb_build_object('prld', prld, 'stage1', s1, 'stage2', s2);
end $$;
revoke all on function public.gidc_prld_robot_status(uuid) from public, anon;
grant execute on function public.gidc_prld_robot_status(uuid) to authenticated;

-- ====================================================================
--  CATCH UP REQUESTS (Andrew, 19 Dec 2026)
--  "a button visible only to admin that can trigger the robot to make any
--  PDFs that are missing ... all of Monday's orders have not had the PDFs
--  or final XMLs made" and "it should be a button in the cutting utility,
--  usable any time".
--  The Cutting screen (tools site) lists orders by their Access OrderID and
--  already knows which have no door drawings. An administrator presses the
--  button; each order becomes a row here. The robot picks them up on its
--  next look (about a minute), does stage 2 for each (door PDFs plus the
--  final XML into the order folder; nothing attached to the portal) and
--  writes the result back. The PRLD comes from the portal order with that
--  Access OrderID, or else from a .prld already in the order folder.
-- ====================================================================
create table if not exists public.prld_robot_requests (
  id              bigserial primary key,
  access_order_id bigint not null,
  order_no        text,
  client          text,
  requested_by    uuid default auth.uid(),
  requested_at    timestamptz not null default now(),
  tries           integer not null default 0,
  done_at         timestamptz,
  ok              boolean,
  message         text,
  folder          text,
  pdfs            integer
);
create index if not exists prld_robot_requests_open on public.prld_robot_requests (access_order_id) where done_at is null;
alter table public.prld_robot_requests enable row level security;
revoke all on table public.prld_robot_requests from public, anon, authenticated;

-- Who may press the button: administrators only (Andrew). An allowlist.
create or replace function public.can_request_prld_robot()
returns boolean language sql stable security definer set search_path = public as $$
  select public.is_admin()
$$;
revoke all on function public.can_request_prld_robot() from public, anon;
grant execute on function public.can_request_prld_robot() to authenticated;

-- p_orders: [{"order_id": 12345, "order_no": "10543", "client": "Smith, John"}, ...]
-- An order already waiting is not added twice. Returns how many were added.
create or replace function public.gidc_prld_robot_request(p_orders jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare
  o jsonb;
  n integer := 0;
  oid bigint;
begin
  if not public.can_request_prld_robot() then
    raise exception 'Only an administrator can ask the PRLD robot for door drawings';
  end if;
  if jsonb_typeof(p_orders) <> 'array' or jsonb_array_length(p_orders) > 200 then
    raise exception 'Send a list of up to 200 orders';
  end if;
  for o in select * from jsonb_array_elements(p_orders) loop
    oid := nullif(o ->> 'order_id', '')::bigint;
    continue when oid is null;
    continue when exists (select 1 from public.prld_robot_requests r where r.access_order_id = oid and r.done_at is null);
    insert into public.prld_robot_requests (access_order_id, order_no, client)
    values (oid, left(o ->> 'order_no', 40), left(o ->> 'client', 120));
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.gidc_prld_robot_request(jsonb) from public, anon;
grant execute on function public.gidc_prld_robot_request(jsonb) to authenticated;

-- The last 14 days of requests, newest first, for the Cutting screen.
create or replace function public.gidc_prld_robot_requests()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.can_request_prld_robot() then
    raise exception 'Not allowed';
  end if;
  return coalesce((select jsonb_agg(to_jsonb(r) - 'requested_by' order by r.requested_at desc)
                     from public.prld_robot_requests r
                    where r.requested_at > now() - interval '14 days'), '[]'::jsonb);
end $$;
revoke all on function public.gidc_prld_robot_requests() from public, anon;
grant execute on function public.gidc_prld_robot_requests() to authenticated;
