-- READ ONLY. Safe to run twice: it only reads. Order page and hardware pick
-- mockup (23 Dec 2026), second look: open Grinyer orders that have handles AND
-- a bypass, compact. One statement.
with o as (
  select c.access_order_id, c.order_no, c.client, c.cut_date, c.order_status, c.info,
         (select count(*) from jsonb_array_elements(c.lines) x where coalesce(x->'sheet'->>'handle','') <> '') as with_handle,
         (select count(*) from jsonb_array_elements(c.lines) x where x->>'type' ilike '%bypass%') as bypass,
         (select count(distinct x->>'type') from jsonb_array_elements(c.lines) x) as types,
         c.lines
    from public.cut_orders c
   where c.order_status not in ('Completed','Cancelled','Invoiced') and c.client not like '___ %, %')
select jsonb_build_object(
  'a', (select jsonb_agg(jsonb_build_object('no', order_no, 'client', client, 'cut', cut_date, 'st', order_status, 'h', with_handle, 'bp', bypass, 't', types) order by (with_handle > 0 and bypass > 0) desc, types desc, cut_date desc) from o),
  'b', (select jsonb_agg(jsonb_build_object('no', order_no, 'info', info, 'lines',
          (select jsonb_agg((l - 'panels') || jsonb_build_object('pn', (select jsonb_agg((p->>'number') || (p->>'position') || case when (p->>'active')::boolean then '*' else '' end || case when (p->>'pin')::boolean then 'p' else '' end || ' ' || coalesce(p->>'style','')) from jsonb_array_elements(l->'panels') p))) from jsonb_array_elements(o.lines) l)))
        from (select * from o where with_handle > 0 and bypass > 0 order by types desc, cut_date desc limit 2) o)
)::text as result;
