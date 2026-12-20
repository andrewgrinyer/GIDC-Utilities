-- Read only check, safe to run twice: changes nothing.
-- The files kept on the order behind Write To Access job 13 (CIN Blaske 5308):
-- name, kind and whether a path is there, for the order folder copy (portal 2.41).
select jsonb_agg(jsonb_build_object('name', f->>'name', 'kind', f->>'kind', 'has_path', (f->>'path') is not null, 'at', f->>'at')) as result
  from public.access_write_jobs j
  join public.dealer_orders o on o.id = j.order_id
  cross join lateral jsonb_array_elements(coalesce(o.files, '[]'::jsonb)) f
 where j.id = 13;
