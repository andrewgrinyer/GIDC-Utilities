-- READ ONLY, safe to run twice. Exact stock (22 Dec 2026): scans and marks (Cutting, Finishing, Packing), pallets as the Packaging list reads them, and paint (no names).
select set_config('request.jwt.claim.sub', (select id::text from profiles where role = 'admin' and active order by email limit 1), false) is not null as who;
select jsonb_build_object(
  'cut', (select jsonb_agg(jsonb_build_array(access_order_id, door_order_id, kind, part, state, (scanned_at at time zone 'America/Toronto')::date)) from cut_scans),
  'fin', (select jsonb_agg(jsonb_build_array(access_order_id, step, state, (made_at at time zone 'America/Toronto')::date)) from finish_marks),
  'pack', (select jsonb_agg(jsonb_build_array(pid, d)) from (select pallet_id as pid, min((made_at at time zone 'America/Toronto')::date) as d from pack_marks where state = 'ok' group by pallet_id) x),
  'pallet_use', supply_pallet_use((current_date - 400)),
  'pallet_ahead', supply_pallet_ahead((current_date + 27))
)::text as dump;
