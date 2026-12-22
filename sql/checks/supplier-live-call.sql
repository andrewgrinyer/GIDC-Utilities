-- READ ONLY. Calls the supplier pages' own database functions on the live
-- database, as an admin and as Elmira's login, the way the pages do.
-- Safe to run twice: it only reads. One statement, because the runner shows
-- only the last result; the parts run left to right.
with ids as (
  select (select id::text from public.profiles where role = 'admin' order by id limit 1) as admin_id,
         (select id::text from public.profiles where regexp_replace(lower(supplier_name), '\s+', '', 'g') = 'elmiradoorandtrim' order by id limit 1) as elm_id)
select jsonb_build_object(
  'a_as_admin', set_config('request.jwt.claim.sub', admin_id, false) is not null and set_config('request.jwt.claims', json_build_object('sub', admin_id, 'role', 'authenticated')::text, false) is not null,
  'b_staff_access', jsonb_array_length(public.sup_staff_list()->'access'),
  'c_staff_orders', jsonb_array_length(public.sup_staff_list()->'orders'),
  'd_portal_links', (select count(*) from jsonb_object_keys(public.sup_staff_list()->'portal')),
  'e_waiting', public.sup_waiting_count(),
  'f_as_elmira', set_config('request.jwt.claim.sub', elm_id, false) is not null and set_config('request.jwt.claims', json_build_object('sub', elm_id, 'role', 'authenticated')::text, false) is not null,
  'g_elmira_vendor', public.sup_supplier_list()->>'vendor',
  'h_elmira_rows', jsonb_array_length(public.sup_supplier_list()->'rows'),
  'i_elmira_supplies', jsonb_array_length(public.sup_supplier_list()->'supplies'),
  'j_server', (select jsonb_build_object('loaded_at', loaded_at, 'last_seen', last_seen, 'orders', orders) from public.sup_state where id = 1),
  'k_queued_access_writes', (select count(*) from public.sup_moves where status = 'queued'),
  'l_lines_with_rec_flag', (select count(*) from public.sup_access a, jsonb_array_elements(a.lines) l where l ? 'rec'),
  'm_partly_received', (select count(*) from public.sup_access a where not a.received
                          and (select coalesce(sum((l->>'qty')::int), 0) from jsonb_array_elements(a.lines) l where (l->>'rec')::boolean) > 0),
  'n_shipments', (select count(*) from public.sup_shipments)
) as result from ids;
