-- READ ONLY. How many orders the Order Details list shows today (before sql/order-list.sql).
select json_build_object(
  'listed_now', (select count(*) from public.cut_orders where cut_date >= current_date - 21),
  'listed_now_retail', (select count(*) from public.cut_orders where cut_date >= current_date - 21 and coalesce(client, '') !~ '^[A-Z]{3} .*, *[0-9]+'),
  'listed_now_dealer', (select count(*) from public.cut_orders where cut_date >= current_date - 21 and coalesce(client, '') ~ '^[A-Z]{3} .*, *[0-9]+'),
  'cut_orders_all', (select count(*) from public.cut_orders)) as result;
