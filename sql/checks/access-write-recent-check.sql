-- Read only check, safe to run twice: changes nothing.
-- The latest Write To Access jobs (Andrew 20 Dec 2026: "the latest test messed up the customer's name").
-- Names are masked: every lower case letter prints as x, so only the shape shows.
select jsonb_agg(x order by (x->>'id')::bigint desc) as result from (
  select jsonb_build_object(
    'id', j.id, 'kind', j.kind, 'status', j.status, 'at', j.done_at, 'order', j.order_id,
    'house', j.plan -> 'house', 'accessOrderId', j.plan -> 'accessOrderId', 'parentAccessOrderId', j.plan -> 'parentAccessOrderId', 'testOnly', j.plan -> 'testOnly', 'target', j.result ->> 'target',
    'est', j.result ->> 'estimate_no', 'job', j.result ->> 'order_no', 'access_order', j.result ->> 'order_id',
    'msg', regexp_replace(coalesce(j.message, ''), '[a-z]', 'x', 'g'),
    'client', (select jsonb_object_agg(k, regexp_replace(coalesce(v #>> '{}', ''), '[a-z]', 'x', 'g'))
                 from jsonb_each(case when jsonb_typeof(j.plan -> 'client') = 'object' then j.plan -> 'client' else '{}'::jsonb end) e(k, v)
                where k ~* 'name|first|last'),
    'order_ref', regexp_replace(coalesce(o.order_ref, ''), '[a-z]', 'x', 'g'),
    'dealer_code', o.customer_name, 'split_of', o.split_of, 'linked', o.access_order_id) x
  from public.access_write_jobs j left join public.dealer_orders o on o.id = j.order_id
  order by j.id desc limit 12) t;
