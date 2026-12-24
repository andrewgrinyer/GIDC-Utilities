-- SAFE TO RUN TWICE. Read only: the last Titan connection check (names, unit numbers, when each last reported).
select at, http_status, units, note,
       (select jsonb_agg(jsonb_build_object('name', r->>'name', 'unit', r->>'unit_number', 'group', r->>'group', 'type', r->>'asset_type',
               'at', r->>'at', 'speed', r->>'speed_kph', 'ignition', r->>'ignition', 'odometer', r->>'odometer_km', 'landmark', r->>'landmark'))
          from jsonb_array_elements(rows) r) as units_seen
  from titan_check where http_status = 200 order by at desc limit 1;
