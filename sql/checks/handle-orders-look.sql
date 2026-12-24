-- READ ONLY. Safe to run twice: it only reads. Handle lines on open orders
-- as Ordered Items holds them (from Access, every 5 min), to plan the
-- handle supplier tool (22 Dec 2026). One statement.
with h as (
  select l.*, split_part(l.item, ', ', 3) as handle, split_part(l.item, ', ', 2) as htype, split_part(l.item, ', ', 4) as finish
    from public.ordered_lines l where l.kind = 'hardware')
select jsonb_build_object(
  'a_by_status', (select jsonb_object_agg(k, n) from (select vendor || ' ' || status as k, count(*) as n from h group by 1) s),
  'b_orders_by_status', (select jsonb_object_agg(k, n) from (select status as k, count(distinct access_order_id) as n from h group by 1) s),
  'c_handles', (select jsonb_agg(x order by n desc) from (select jsonb_build_object('handle', handle, 'type', htype, 'n', count(*), 'open', count(*) filter (where status <> 'received')) as x, count(*) as n from h group by handle, htype) s),
  'd_finishes', (select jsonb_object_agg(k, n) from (select finish as k, count(*) as n from h group by 1) s),
  'e_open_sample', (select jsonb_agg(x) from (select jsonb_build_object('po', po, 'order', order_no, 'status', order_status, 'sold', sales_date, 'install', install_date, 'st', status, 'item', item, 'qty', qty, 'line', line_status) as x
       from h where status <> 'received' order by sales_date desc limit 60) s),
  'f_supplier_tables', (select jsonb_object_agg(vendor, coalesce(company, '')) from public.sup_settings),
  'g_hdw_po_vendors', (select jsonb_object_agg(k, n) from (select vendor as k, count(*) as n from public.ordered_lines group by 1) s)
) as result;
