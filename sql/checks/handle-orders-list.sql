-- READ ONLY. Safe to run twice: it only reads. Every open handle order
-- (handle lines not yet received), one row per Access order, for Andrew to
-- choose Cedar Shoppe or Elmira (22 Dec 2026). One statement.
select jsonb_agg(x order by (x->>'sold') desc) as result from (
  select jsonb_build_object('order', order_no, 'po', po, 'client', client, 'status', order_status, 'sold', sales_date,
           'install', install_date, 'st', string_agg(distinct status, '/'), 'lines', count(*), 'qty', sum(qty),
           'items', string_agg(regexp_replace(item, '^Opening [^,]*, ', '') || ' x' || qty::int, '; ' order by line_id)) as x,
         max(sales_date) as sold
    from public.ordered_lines where kind = 'hardware' and status <> 'received'
   group by access_order_id, order_no, po, client, order_status, sales_date, install_date) s;
