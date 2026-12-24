-- READ ONLY. Safe to run twice: it only reads. Order page and hardware pick
-- mockup (23 Dec 2026): find a real order with a mix of door types and
-- handles, and show its door lines as the cutting sync holds them. One statement.
with o as (
  select c.*,
         (select count(distinct x->>'type') from jsonb_array_elements(c.lines) x) as types,
         (select count(*) from jsonb_array_elements(c.lines) x where coalesce((x->>'handle')::text,'') <> '') as with_handle
    from public.cut_orders c)
select jsonb_build_object(
  'a_candidates', (select jsonb_agg(x) from (select jsonb_build_object('no', order_no, 'client', client, 'cut', cut_date, 'status', order_status,
        'lines', jsonb_array_length(lines), 'types', types, 'with_handle', with_handle,
        'type_list', (select jsonb_agg(distinct y->>'type') from jsonb_array_elements(lines) y)) as x
      from o order by types desc, with_handle desc, cut_date desc limit 25) s),
  'b_keys', (select jsonb_agg(distinct k) from o, jsonb_array_elements(o.lines) l, jsonb_object_keys(l) k),
  'c_5208', (select to_jsonb(c) - 'pulled_at' from public.cut_orders c where order_no = '5208'),
  'd_best', (select to_jsonb(c) - 'pulled_at' from o c where c.order_no <> '5208' order by types desc, with_handle desc, cut_date desc limit 1)
) as result;
