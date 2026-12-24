-- READ ONLY. The order list after its first load.
select json_build_object('state', (select row_to_json(s) from public.order_list_state s),
  'retail', (select count(*) from public.order_list where not dealer), 'dealer', (select count(*) from public.order_list where dealer),
  'open_retail', (select count(*) from public.order_list where not dealer and coalesce(status, '') !~* 'complet|cancel|invoic'),
  'gdl_open', (select count(*) from public.order_list where not dealer and 'gdl' = any(kinds) and coalesce(status, '') !~* 'complet|cancel|invoic'),
  'closets_open', (select count(*) from public.order_list where not dealer and 'closets' = any(kinds) and coalesce(status, '') !~* 'complet|cancel|invoic')) as result;
