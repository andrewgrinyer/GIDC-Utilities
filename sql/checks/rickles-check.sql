-- READ ONLY. Safe to run twice. (Andrew 21 Dec: CLE Rickles "no lockset", "no measurement behind door 1")
select jsonb_build_object('order', o.id, 'status', o.status, 'created', o.created_at, 'updated', o.updated_at,
  'files', (select jsonb_agg(jsonb_build_object('kind', f->>'kind', 'name_len', length(f->>'name'), 'ext', substring(f->>'name' from '\.[A-Za-z]+$'), 'at', f->>'at')) from jsonb_array_elements(coalesce(o.files,'[]'::jsonb)) f),
  'form_keys', (select jsonb_agg(k) from jsonb_object_keys(o.form) k),
  'rows', (select jsonb_agg(jsonb_build_object('opening', r->>'opening', 'type', r->>'doorType', 'fromXml', r->'fromXml', 'fromSheet', r->'fromSheet', 'held', r->'held',
     'stdW', r->'stdW', 'minW', r->'minW', 'xmlOpen', r->'xmlOpen', 'lockType', r->'lockType', 'width', r->'width', 'height', r->'height', 'qty', r->'qty',
     'keys', (select jsonb_agg(k) from jsonb_object_keys(r) k))) from jsonb_array_elements(o.form->'rows') r))
from public.dealer_orders o
where upper(coalesce(o.customer_name,'')) = 'CLE' and o.order_ref ilike '%rickle%';
