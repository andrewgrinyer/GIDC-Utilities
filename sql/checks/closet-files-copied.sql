-- READ ONLY, safe to run twice. Every closet PDF copied into the apps (Andrew 24 Dec:
-- "The installers and orders shouldn't have all the other pricing and forms").
select c.order_id, coalesce(l.order_no, '') as order_no, coalesce(l.client, '') as client, c.name, c.bytes, c.saved_at,
       (select count(*) from install_jobs j where j.access_order_id = c.order_id) as installer_jobs
  from public.install_closet_files c left join public.order_list l on l.order_id = c.order_id
 order by c.order_id, c.name;
