-- Read only: Elmira door orders with the Date Ordered they have now (sheet or confirmation),
-- with the Access order number, to compare with the Access Ordered note. Safe to run twice (reads only).
select coalesce(jsonb_agg(jsonb_build_object('po', a.po, 'order_no', a.order_no, 'sheet', o.date_ordered, 'so', o.sales_order, 'sold', a.sales_date) order by a.order_no), '[]'::jsonb) as rows
  from public.sup_access a left join public.sup_orders o on o.po = a.po and o.kind = a.kind and o.vendor = a.vendor
 where a.kind = 'doors' and a.sent and not a.received;
