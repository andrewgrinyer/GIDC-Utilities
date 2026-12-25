-- SAFE TO RUN TWICE: read only. Latest PRLD robot catch up requests and runs.
select 'request' as kind, id::text, order_no as ref, client, tries, ok, done_at, left(message, 160) as message
  from public.prld_robot_requests where requested_at > now() - interval '2 days'
union all
select 'run', order_id::text, stage::text, null, null, ok, null, left(message, 160)
  from public.prld_robot_runs where order_id in (select id from public.dealer_orders where access_order_no::text in ('5313','5314'))
 order by 1, 2;
