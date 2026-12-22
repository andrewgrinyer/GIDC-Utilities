-- READ ONLY. Calls the supplier pages' own database functions on the live
-- database, as an admin and as Elmira's login, the way the pages do. Safe to run twice: it only reads.
select set_config('request.jwt.claim.sub', (select id::text from public.profiles where role = 'admin' order by id limit 1), false) is not null as as_admin,
       set_config('request.jwt.claims', json_build_object('sub', (select id::text from public.profiles where role = 'admin' order by id limit 1), 'role', 'authenticated')::text, false) is not null as claims;
select jsonb_build_object('staff_access', jsonb_array_length(public.sup_staff_list()->'access'),
                          'staff_orders', jsonb_array_length(public.sup_staff_list()->'orders'),
                          'portal_links', (select count(*) from jsonb_object_keys(public.sup_staff_list()->'portal')),
                          'waiting', public.sup_waiting_count()) as staff_page;
select set_config('request.jwt.claim.sub', (select id::text from public.profiles where regexp_replace(lower(supplier_name), '\s+', '', 'g') = 'elmiradoorandtrim' limit 1), false) is not null as as_elmira,
       set_config('request.jwt.claims', json_build_object('sub', (select id::text from public.profiles where regexp_replace(lower(supplier_name), '\s+', '', 'g') = 'elmiradoorandtrim' limit 1), 'role', 'authenticated')::text, false) is not null as claims;
select jsonb_build_object('vendor', public.sup_supplier_list()->>'vendor', 'rows', jsonb_array_length(public.sup_supplier_list()->'rows'),
                          'supplies', jsonb_array_length(public.sup_supplier_list()->'supplies')) as elmira_page;
select jsonb_build_object('loaded_at', loaded_at, 'last_seen', last_seen, 'orders', orders) as server from public.sup_state where id = 1;
select jsonb_build_object('queued_moves', (select count(*) from public.sup_moves where status = 'queued')) as access_writes;
