-- READ ONLY, safe to run twice. Open retail orders that sold doors but carry no door lines.
-- open retail orders that sold doors but carry no lines
select order_id, order_no, status, completed, doors, gdl_doors, kinds
  from public.order_list
 where not dealer and (doors > 0 or gdl_doors > 0) and jsonb_array_length(lines) = 0
   and coalesce(status, '') !~* 'complet|cancel|invoic'
 order by order_id desc limit 40;
