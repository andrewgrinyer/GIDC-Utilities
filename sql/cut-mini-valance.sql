-- =====================================================================
--  GIDC · Bifold top mini valance on the Cutting screen (20 Dec 2026)
--
--  SAFE TO RUN TWICE. One "create or replace" function, nothing else.
--
--  Andrew 20 Dec: a bifold with Top Mini Valance (Final Measure 1.26, kept
--  on the portal order line as final.miniValance 'yes') gets a mini valance
--  on its Cutting drawing: the door stop (11 mm x 1 1/4") as the face,
--  narrow part down, pine 1/4" shorter behind it, full opening width.
--  Access has no box for it. cut_mini_valance() gives the Cutting screen,
--  per Access order, the openings with it (can_use_cutting() only).
-- =====================================================================
create or replace function public.cut_mini_valance(p_orders integer[])
returns table (access_order_id integer, opening text)
language sql stable security definer set search_path = public as $$
  select distinct (o.access_order_id::text)::integer, r ->> 'opening'
    from public.dealer_orders o, jsonb_array_elements(coalesce(o.form -> 'rows', '[]'::jsonb)) r
   where public.can_use_cutting()
     and o.access_order_id::text ~ '^\d+$'
     and o.access_order_id::text = any(p_orders::text[])
     and coalesce(r ->> 'doorType', '') ~* 'bifold'
     and r -> 'final' ->> 'miniValance' = 'yes'
$$;
revoke all on function public.cut_mini_valance(integer[]) from public, anon;
grant execute on function public.cut_mini_valance(integer[]) to authenticated;
