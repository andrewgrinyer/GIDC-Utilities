-- READ ONLY, safe to run twice. Door lines the order list sync sends (Andrew 24 Dec "show all the doors").
select (select loaded_at from public.order_list_state) as loaded_at,
       count(*) filter (where jsonb_array_length(lines) > 0) as orders_with_lines,
       coalesce(sum(jsonb_array_length(lines)), 0) as lines,
       count(*) filter (where jsonb_array_length(lines) > 0 and not exists (select 1 from public.cut_orders c where c.access_order_id = order_id)) as not_on_cutting_with_lines
  from public.order_list where not dealer;
-- open retail orders that sold doors but carry no lines
select order_id, order_no, status, completed, doors, gdl_doors, kinds
  from public.order_list
 where not dealer and (doors > 0 or gdl_doors > 0) and jsonb_array_length(lines) = 0
   and coalesce(status, '') !~* 'complet|cancel|invoic'
 order by order_id desc limit 40;
