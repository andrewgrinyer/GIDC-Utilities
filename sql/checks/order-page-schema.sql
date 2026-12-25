-- READ ONLY. Safe to run twice: it only reads. Order page build (23 Dec 2026):
-- columns of the tables the page could read, and sample links. One statement.
select jsonb_build_object(
  'cols', (select jsonb_object_agg(table_name, cols) from (select table_name, jsonb_agg(column_name || ' ' || data_type order by ordinal_position) as cols
     from information_schema.columns where table_schema = 'public'
      and table_name in ('cut_orders','ordered_lines','sup_access','sup_orders','dealer_orders','jobs','hw_scan_learned','profiles','finish_marks','pack_marks','supply_items','pallets','pallet_orders')
     group by table_name) s),
  'roles', (select jsonb_agg(distinct role) from public.profiles),
  'cut_window', (select jsonb_build_object('min', min(cut_date), 'max', max(cut_date), 'n', count(*)) from public.cut_orders),
  'ol_sample', (select jsonb_agg(to_jsonb(l)) from (select * from public.ordered_lines where order_no in ('5208','5205') limit 6) l),
  'do_link', (select jsonb_agg(jsonb_build_object('id', id, 'access', access_order_no, 'keys', (select jsonb_agg(k) from jsonb_object_keys(to_jsonb(d)) k))) from (select * from public.dealer_orders where access_order_no in ('5208','5205') limit 2) d)
)::text as result;
