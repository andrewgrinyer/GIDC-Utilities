-- READ ONLY. Doors Access has on each open retail order vs the door lines Order Details can show (24 Dec).
select l.order_no, l.client, l.status, l.kinds, l.doors as access_doors, l.gdl_doors as access_gdl,
       c.access_order_id is not null as on_cutting,
       (select coalesce(sum((x->>'qty')::int) filter (where not coalesce((x->>'gdl')::boolean, false)), 0) from jsonb_array_elements(coalesce(c.lines, '[]')) x) as shown_doors,
       (select count(*) filter (where coalesce((x->>'gdl')::boolean, false)) from jsonb_array_elements(coalesce(c.lines, '[]')) x) as shown_gdl_lines
from public.order_list l left join public.cut_orders c on c.access_order_id = l.order_id
where not l.dealer and l.completed is null and (l.doors > 0 or l.gdl_doors > 0 or 'closets' = any(l.kinds))
order by l.sold desc limit 200;
