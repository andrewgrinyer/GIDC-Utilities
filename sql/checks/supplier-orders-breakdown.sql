-- READ ONLY breakdown of the Access orders the supplier tracker holds. Safe to run twice: it only reads.
select jsonb_build_object(
  'received', (select count(*) from public.sup_access where received),
  'not_sent', (select jsonb_agg(po || ' ' || order_no || ' ' || coalesce(order_status, '')) from public.sup_access where not sent and not received),
  'open_sent', (select count(*) from public.sup_access where sent and not received),
  'open_sent_on_sheet', (select count(*) from public.sup_access a where sent and not received and exists (select 1 from public.sup_orders o where upper(o.po) = a.po)),
  'open_sent_not_on_sheet', (select jsonb_agg(po || ' | ' || order_no || ' | ' || coalesce(order_status, '') || ' | cut ' || coalesce(cut::text, '-') || ' | ' || doors || ' doors | ' ||
       (select string_agg(distinct coalesce(l->>'type', '?') || ' ' || coalesce(nullif(l->>'style', ''), 'no style'), ', ') from jsonb_array_elements(a.lines) l)
       order by cut nulls first)
     from public.sup_access a where sent and not received and not exists (select 1 from public.sup_orders o where upper(o.po) = a.po)),
  'sheet_received', (select jsonb_agg(a.po) from public.sup_access a where received and exists (select 1 from public.sup_orders o where upper(o.po) = a.po)),
  'statuses', (select jsonb_object_agg(s, n) from (select coalesce(order_status, '?') || case when received then ' (received)' else '' end as s, count(*) n from public.sup_access group by 1) x)
) as result;
