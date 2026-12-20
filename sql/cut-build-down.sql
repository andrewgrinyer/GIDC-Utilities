-- =====================================================================
--  GIDC · Oversized Valance Build Down on the Cutting screen (20 Dec 2026)
--
--  SAFE TO RUN TWICE. One "create or replace" function, nothing else.
--
--  Andrew 20 Dec: a bypass opening with Oversized Valance Build Down ticked
--  in the measurement app (Quotation Utility, option v.valance) gets the
--  7 1/4" oversize valance with two 2x4s under the pine on its Cutting
--  drawing. Access has no box for it, so this reads the tick from the
--  measurement job the Grinyer portal order was made from.
--  cut_build_down() gives the Cutting screen, per Access order, the
--  openings with the tick (can_use_cutting() only).
-- =====================================================================
create or replace function public.cut_build_down(p_orders integer[])
returns table (access_order_id integer, opening text)
language sql stable security definer set search_path = public as $$
  select distinct (o.access_order_id::text)::integer, op ->> 'number'
    from public.measurement_portal_orders m
    join public.dealer_orders o on o.id = m.order_id
    join public.jobs j on j.id = m.job_id,
         jsonb_array_elements(coalesce(j.data -> 'openings', '[]'::jsonb)) op,
         jsonb_array_elements(coalesce(op -> 'options', '[]'::jsonb)) v
   where public.can_use_cutting()
     and o.access_order_id::text ~ '^\d+$'
     and o.access_order_id::text = any(p_orders::text[])
     and coalesce((v ->> 'include')::boolean, false)
     and coalesce(v -> 'v' ->> 'doorType', '') ~* 'bypass'
     and coalesce((v -> 'v' ->> 'valance')::boolean, false)
$$;
revoke all on function public.cut_build_down(integer[]) from public, anon;
grant execute on function public.cut_build_down(integer[]) to authenticated;
