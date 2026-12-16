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
