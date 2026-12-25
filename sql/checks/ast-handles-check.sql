-- SAFE TO RUN TWICE. Read only: handle types on Double Swing AST lines (type 8), to see if the passive door's dummy is ordered.
select coalesce(l->>'handle_type', '') as handle_type, count(*) as lines, count(distinct o.order_no) as orders,
       (array_agg(distinct o.order_no))[1:8] as sample_orders
  from cut_orders o, jsonb_array_elements(o.lines) l
 where (l->>'type_id') = '8'
 group by 1 order by 2 desc;
