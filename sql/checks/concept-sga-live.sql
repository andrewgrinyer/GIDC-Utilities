-- READ ONLY. Calls the Concept SGA (GDL), door and handle staff functions on
-- the live database as an admin, the way the pages do.
-- Safe to run twice: it only reads. One statement, because the runner shows
-- only the last result.
with ids as (select (select id::text from public.profiles where role = 'admin' order by id limit 1) as admin_id)
select jsonb_build_object(
  'a_as_admin', set_config('request.jwt.claims', json_build_object('sub', admin_id, 'role', 'authenticated')::text, false) is not null
                and set_config('request.jwt.claim.sub', admin_id, false) is not null,
  'b_access_by_kind', (select jsonb_object_agg(kind, n) from (select kind, count(*) n from public.sup_access group by kind) x),
  'c_orders_by_kind', (select jsonb_object_agg(kind, n) from (select kind, count(*) n from public.sup_orders group by kind) x),
  'd_gdl_staff_access', jsonb_array_length(public.sup_staff_list('gdl')->'access'),
  'e_gdl_staff_orders', jsonb_array_length(public.sup_staff_list('gdl')->'orders'),
  'f_doors_staff_orders', jsonb_array_length(public.sup_staff_list('doors')->'orders'),
  'g_handles_staff_access', jsonb_array_length(public.sup_staff_list('handles')->'access'),
  'h_gdl_extra', public.sup_gdl_extra(),
  'i_gdl_waiting', public.sup_gdl_waiting_count(),
  'j_door_waiting', public.sup_waiting_count(),
  'k_gdl_settings', (select to_jsonb(s) from public.sup_settings s where s.kind = 'gdl' limit 1),
  'l_gdl_initial_dates', (select count(*) from public.sup_dates d join public.sup_orders o on o.id = d.sup_order where o.kind = 'gdl'),
  'm_queued_moves', (select count(*) from public.sup_moves where status = 'queued')
) as result from ids;
