-- READ ONLY. Safe to run twice: it only reads. Each live handle order with
-- the vendor picked (if any), who picked it and when. One statement.
select jsonb_agg(jsonb_build_object('po', a.po, 'order', a.order_no, 'sent', a.sent, 'hw', a.hw,
  'vendor', a.vendor, 'by', c.chosen_name, 'at', c.chosen_at, 'sales_date', a.sales_date, 'cut', a.cut) order by a.po) as result
from public.sup_access a left join public.sup_choice c on c.kind = a.kind and c.order_no = a.order_no
where a.kind = 'handles';
