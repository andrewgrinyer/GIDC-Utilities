-- SAFE TO RUN TWICE. Read only: GIDC bypass lines (not GDL) with and without a valance length, by cut date.
select coalesce((l->>'valance')::numeric, 0) > 0 as has_valance,
       (o.cut_date >= current_date) as cut_today_or_later,
       count(*) as lines, count(distinct o.order_no) as orders,
       (array_agg(distinct o.order_no))[1:12] as sample_orders
  from cut_orders o, jsonb_array_elements(o.lines) l
 where (l->>'type_id') = '4' and not coalesce((l->>'gdl')::boolean, false)
 group by 1, 2 order by 1, 2;
