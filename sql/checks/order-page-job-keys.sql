-- READ ONLY. Safe to run twice: it only reads. Order page build (23 Dec 2026):
-- which keys the Quotation Utility job and the portal order carry for 5208/5205.
select jsonb_build_object(
  'jobs', (select jsonb_agg(jsonb_build_object('no', access_order_no, 'cust', customer,
     'top', (select jsonb_agg(k) from jsonb_object_keys(data) k),
     'small', (select jsonb_object_agg(k, v) from jsonb_each(data) e(k, v) where jsonb_typeof(v) in ('string','number','boolean') and length(v::text) < 80)))
     from public.jobs where access_order_no in ('5208','5205')),
  'form', (select jsonb_agg(jsonb_build_object('no', access_order_no,
     'top', (select jsonb_agg(k) from jsonb_object_keys(form) k),
     'row0', (select jsonb_agg(k) from jsonb_object_keys(coalesce(form->'rows'->0, '{}'::jsonb)) k)))
     from public.dealer_orders where access_order_no in ('5208','5205'))
)::text as result;
