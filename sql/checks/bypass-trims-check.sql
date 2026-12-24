-- SAFE TO RUN TWICE. Read only: how real bypass lines carry bump stops and floor strips (ticks versus lengths).
select coalesce((l->>'bump_stops')::boolean, false) as bump_tick,
       coalesce((l->>'bump_l')::numeric, 0) > 0 or coalesce((l->>'bump_r')::numeric, 0) > 0 as bump_lengths,
       coalesce((l->>'floor_strip')::boolean, false) as floor_strip,
       coalesce((l->>'valance')::numeric, 0) > 0 as valance,
       count(*) as lines, min(o.order_no) as sample_order
  from cut_orders o, jsonb_array_elements(o.lines) l
 where (l->>'type_id') = '4'
 group by 1, 2, 3, 4 order by 5 desc;
