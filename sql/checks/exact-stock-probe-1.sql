-- READ ONLY, safe to run twice. Exact stock (22 Dec 2026): what the scans and the supplies tables hold, to plan stock from real events.
select jsonb_build_object(
  'items', (select jsonb_agg(jsonb_build_object('cat', i.category, 'name', i.shop_name, 'uses', i.uses, 'spec', i.spec, 'per', i.per_unit, 'waste', i.waste_pct,
      'last_count', (select c.counted_on from supply_counts c where c.item_id = i.id order by c.counted_on desc, c.created_at desc limit 1),
      'count_qty', (select c.qty from supply_counts c where c.item_id = i.id order by c.counted_on desc, c.created_at desc limit 1))
      order by i.category, i.shop_name) from supply_items i),
  'sched', (select jsonb_agg(x) from (select uses, count(*) n, min(need_on) lo, max(need_on) hi, sum(amount) amt from supply_schedule group by uses order by uses) x),
  'cut_scans', (select jsonb_agg(x) from (select kind, coalesce(part,'-') part, how, state, count(*) n, min(scanned_at)::date lo, max(scanned_at)::date hi from cut_scans group by 1,2,3,4 order by 1,2,3,4) x),
  'finish', (select jsonb_agg(x) from (select step, how, state, count(*) n, min(made_at)::date lo, max(made_at)::date hi from finish_marks group by 1,2,3 order by 1,2,3) x),
  'pack', (select jsonb_agg(x) from (select pass, how, state, count(*) n, count(distinct pallet_id) pallets, min(made_at)::date lo, max(made_at)::date hi from pack_marks group by 1,2,3 order by 1,2,3) x),
  'cut_orders', (select jsonb_build_object('n', count(*), 'lo', min(cut_date), 'hi', max(cut_date)) from cut_orders),
  'line_keys', (select jsonb_agg(distinct k) from cut_orders o, jsonb_array_elements(o.lines) l, jsonb_object_keys(l) k),
  'sample_line', (select l from cut_orders o, jsonb_array_elements(o.lines) l where coalesce((l->>'valance')::numeric,0) > 0 limit 1),
  'paint_sched', (select jsonb_agg(x) from (select count(*) n, min(prime_on) plo, max(paint_on) phi from paint_schedule) x),
  'paint_cols', (select jsonb_agg(column_name) from information_schema.columns where table_name = 'paint_schedule'),
  'pallets_recent', (select jsonb_agg(x) from (select p.id, p.name, p.created_at::date made, p.closed_at::date closed,
       (select min(m.made_at)::date from pack_marks m where m.pallet_id = p.id and m.state = 'ok') first_mark
       from pallets p where p.created_at > now() - interval '40 days' order by p.created_at) x)
) as probe;
