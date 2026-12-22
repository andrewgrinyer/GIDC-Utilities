-- SAFE TO RUN TWICE: asks the PRLD robot again for job 5290 (CIN Hoskins),
-- only when no request for it is already waiting. Andrew 19 Dec 2026: the
-- first three tries failed on a scaled screen before the 100% fix.
insert into public.prld_robot_requests (access_order_id, order_no, client)
select 5292, '5290', 'CIN Hoskins, 833'
 where not exists (select 1 from public.prld_robot_requests where access_order_id = 5292 and done_at is null);
select id, order_no, tries, done_at from public.prld_robot_requests where access_order_id = 5292 order by id;
