-- Read only check, safe to run twice: changes nothing. Double bifolds on the Cutting screen whose
-- width trim is 2" or less (the rule Andrew changed 21 Dec), with whether any door is cut yet.
select o.access_order_id, o.order_no, o.client, o.cut_date, l->>'opening' as opening,
       (l->>'qty')::numeric as qty, (l->>'order_w')::numeric as order_w, (l->>'open_w')::numeric as open_w,
       (l->>'order_w')::numeric * (l->>'qty')::numeric - (l->>'open_w')::numeric as off,
       l->>'status' as access_status,
       (select count(*) from public.cut_scans s where s.door_order_id = (l->>'id')::int and s.kind = 'door' and s.state <> 'undone') as doors_scanned
  from public.cut_orders o, jsonb_array_elements(o.lines) l
 where (l->>'type_id')::int in (3, 11) and coalesce((l->>'qty')::numeric, 1) >= 2
   and (l->>'open_w') is not null
 order by o.cut_date desc, o.order_no;
