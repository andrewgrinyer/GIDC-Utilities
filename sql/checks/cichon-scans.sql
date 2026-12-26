-- READ ONLY. Cichon order: recent pick scans with what the lookup said, and the pick rows.
select set_config('request.jwt.claim.sub', (select id::text from public.profiles where role = 'admin' and email ilike 'andrew@%' limit 1), false);
select json_build_object(
  'orders', (select json_agg(json_build_object('id', access_order_id, 'no', order_no, 'client', client)) from public.cut_orders where client ilike '%cichon%'),
  'scans', (select json_agg(x order by x.made_at desc) from (select s.made_at, s.code, s.result, s.how, s.note, s.line_key,
      (select json_build_object('found', l.found, 'title', l.title, 'mpn', l.mpn, 'raw_color', l.raw->>'color', 'prod', public.hw_product(l.mpn, l.title, l.raw->>'color'))
         from public.hw_lookups l where s.code ~ '^G:' and lpad(l.code, 14, '0') = substring(s.code from 3) limit 1) look
     from public.hw_pick_scans s where s.order_id in (select access_order_id from public.cut_orders where client ilike '%cichon%') order by s.made_at desc limit 30) x),
  'rows', (select json_agg(json_build_object('item', r->>'item', 'colour', r->>'colour', 'hname', r->>'hname', 'func', r->>'func', 'trim', r->>'trim', 'qty', r->'qty', 'picked', r->'picked'))
     from public.cut_orders c, jsonb_array_elements(public.order_pick_lines(c.access_order_id)) r where c.client ilike '%cichon%' and r->>'kind' = 'handle'),
  'trims_open', (select json_agg(distinct jsonb_build_object('handle', l->'sheet'->>'handle', 'trim', l->'sheet'->>'trim_style', 'style', l->'sheet'->>'handle_style'))
     from public.cut_orders c, jsonb_array_elements(c.lines) l where c.cut_date >= current_date - 30 and nullif(l->'sheet'->>'handle', '') is not null)) as result;
