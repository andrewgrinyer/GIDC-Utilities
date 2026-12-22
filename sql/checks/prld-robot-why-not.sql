-- SAFE TO RUN TWICE: read only. Why the PRLD robot did not pick up recent
-- dealer orders (Andrew 21 Dec 2026: CLE Clark, Rickles, jobs 5310/5311).
select o.order_ref, o.customer_name, o.status, o.access_order_no, o.access_order_id,
       (o.form->'fromJob') is not null as grinyer,
       o.created_at, o.updated_at,
       (select jsonb_agg(jsonb_build_object('name', f->>'name', 'at', f->>'at'))
          from jsonb_array_elements(coalesce(o.files, '[]'::jsonb)) f where f->>'kind' = 'prld') as prlds,
       (select jsonb_agg(jsonb_build_object('stage', r.stage, 'ok', r.ok))
          from public.prld_robot_runs r where r.order_id = o.id) as runs
  from public.dealer_orders o
 where o.order_ref ilike any (array['%clark%','%rickles%']) or o.customer_name ilike any (array['%clark%','%rickles%'])
    or o.access_order_no::text in ('5308','5309','5310','5311','5312','5313','5314')
    or o.status in ('doors_ordered','under_review')
 order by o.access_order_no desc nulls first
 limit 60;
