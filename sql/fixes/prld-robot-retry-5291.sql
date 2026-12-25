-- SAFE TO RUN TWICE: asks the PRLD robot again for job 5291 (CIN Mayer),
-- only when no request for it is already waiting. Andrew 19 Dec 2026: the
-- first three tries failed on a scaled screen before the 100% fix.
insert into public.prld_robot_requests (access_order_id, order_no, client)
select 5293, '5291', 'CIN Mayer, 9996'
 where not exists (select 1 from public.prld_robot_requests where access_order_id = 5293 and done_at is null);
select id, order_no, tries, done_at from public.prld_robot_requests where access_order_id = 5293 order by id;
