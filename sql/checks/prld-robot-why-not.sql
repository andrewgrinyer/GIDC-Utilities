-- SAFE TO RUN TWICE: read only. Why the PRLD robot did not pick up recent
-- dealer orders (Andrew 21 Dec 2026: CLE Clark, Rickles, jobs 5310/5311).
select o.order_ref, o.customer_name, o.status, o.access_order_no, o.access_order_id,
       (o.form->'fromJob') is not null as grinyer,
       o.created_at, o.updated_at,
       (select jsonb_agg(jsonb_build_object('name', f->>'name', 'at', f->>'at'))
          from jsonb_array_elements(coalesce(o.files, '[]'::jsonb)) f where f->>'kind' = 'prld') as prlds,
       (select jsonb_agg(jsonb_build_object('stage', r.stage, 'ok', r.ok, 'at', r.created_at))
          from public.prld_robot_runs r where r.order_id = o.id) as runs
  from public.dealer_orders o
 where o.updated_at > now() - interval '5 days'
    or o.access_order_no in ('5310','5311')
 order by o.updated_at desc
 limit 40;
