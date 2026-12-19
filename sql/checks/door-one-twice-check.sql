-- Read only check, safe to run twice: changes nothing.
-- Why does one Grinyer portal order show door 1 twice (Andrew, 19 Dec 2026)?
-- Prints no names, addresses, phones or prices: door numbers and door types only.
with o as (
  select d.* from public.dealer_orders d where d.order_ref ilike '%steffens%'
), j as (
  select jb.* from public.jobs jb where jb.customer ilike '%steffens%' or jb.data ->> 'customer' ilike '%steffens%'
)
select jsonb_build_object(
  'orders', (select jsonb_agg(jsonb_build_object(
      'id', o.id, 'status', o.status, 'created', o.created_at, 'split_of', o.split_of, 'access_order_id', o.access_order_id,
      'from_job', o.form -> 'fromJob' -> 'id', 'final_confirmed', o.form -> 'finalMeasure' -> 'confirmedAt',
      'link', (select to_jsonb(m) - 'customer' from public.measurement_portal_orders m where m.order_id = o.id),
      'rows', (select jsonb_agg(jsonb_build_object('n', n, 'id', r ->> 'id', 'opening', r ->> 'opening', 'loc', r ->> 'location',
                 'prod', r ->> 'productType', 'type', coalesce(r ->> 'doorType', r ->> 'type'), 'style', coalesce(r ->> 'doorStyle', r ->> 'style'),
                 'qty', r ->> 'qty', 'w', r ->> 'width', 'h', r ->> 'height', 'final', r ? 'final', 'sold', (r -> 'sold') - 'paintColour') order by n)
               from jsonb_array_elements(coalesce(o.form -> 'rows', '[]'::jsonb)) with ordinality t(r, n)),
      'fm_changes', o.form -> 'finalMeasure' -> 'changes')) from o),
  'jobs', (select jsonb_agg(jsonb_build_object(
      'id', j.id, 'updated', j.updated_at,
      'portal_from', public.gidc_job_portal_lines(j.data) ->> 'from',
      'portal_lines', (select jsonb_agg(jsonb_build_object('opening', l ->> 'opening', 'loc', l ->> 'location', 'prod', l ->> 'productType',
                         'type', l ->> 'doorType', 'style', l ->> 'doorStyle', 'qty', l ->> 'qty'))
                       from jsonb_array_elements(public.gidc_job_portal_lines(j.data) -> 'lines') l),
      'openings', (select jsonb_agg(jsonb_build_object('number', op ->> 'number', 'loc', op ->> 'location', 'qty', op ->> 'qty',
                     'options', (select jsonb_agg(jsonb_build_object('k', k, 'include', x ->> 'include', 'prod', x -> 'v' ->> 'productType',
                                   'type', x -> 'v' ->> 'doorType', 'style', x -> 'v' ->> 'doorStyle'))
                                 from jsonb_array_elements(coalesce(op -> 'options', '[]'::jsonb)) with ordinality b(x, k))))
                   from jsonb_array_elements(coalesce(j.data -> 'openings', '[]'::jsonb)) op),
      'removed', (select jsonb_agg(r ->> 'number') from jsonb_array_elements(coalesce(j.data -> 'removedOpenings', '[]'::jsonb)) r),
      'orig_numbers', (select jsonb_agg(op ->> 'number') from jsonb_array_elements(coalesce(j.data -> 'orig' -> 'openings', '[]'::jsonb)) op),
      'signed_option', j.data -> 'signedOption', 'data_keys', (select jsonb_agg(k) from jsonb_object_keys(j.data) k))) from j)
) as result;
