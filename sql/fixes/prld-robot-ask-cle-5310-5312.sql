-- SAFE TO RUN TWICE: asks the PRLD robot for door PDFs + XML on the CLE
-- orders Clark (job 5310), Ralph (5311) and Rickles (5312), the same way the
-- Cutting screen button does. Andrew 21 Dec 2026: the robot had not done them
-- (they are still Under Review on the portal; the robot only does Doors Ordered).
-- Only adds a request when none is already waiting for that order.
insert into public.prld_robot_requests (access_order_id, order_no, client)
select v.id, v.no, v.client
  from (values (5312, '5310', 'CLE Clark'), (5313, '5311', 'CLE Ralph'), (5314, '5312', 'CLE Rickles')) v(id, no, client)
 where not exists (select 1 from public.prld_robot_requests r where r.access_order_id = v.id and r.done_at is null);
select id, order_no, client, tries, done_at from public.prld_robot_requests where access_order_id in (5312, 5313, 5314) order by id;
