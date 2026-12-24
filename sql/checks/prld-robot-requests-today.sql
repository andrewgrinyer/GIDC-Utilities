-- READ ONLY. PRLD robot requests made since 24 Dec 13:55 UTC (was Make Drawings on Order Details pressed?).
select access_order_id, order_no, requested_at, done_at, ok, tries, message from public.prld_robot_requests
 where requested_at > '2026-12-24 13:55+00' order by requested_at;
