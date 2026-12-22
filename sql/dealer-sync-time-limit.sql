-- =====================================================================
--  GIDC  ·  Give the server side login more time (21 Dec 2026)
--  SAFE TO RUN TWICE. Only sets a time limit; changes no data.
--
--  The dealer sync (edge function dealer-sync, called by the server with
--  the service key) runs gidc_sync_dealer_orders(), which updates every
--  matched portal order, and each update reprices the order
--  (dealer_orders_guard -> gidc_order_total). From 21 Dec 4 PM it went
--  past the 8 second limit the service login inherits from authenticator
--  ("canceling statement due to statement timeout"), so no order status
--  could reach the portal.
--
--  service_role is only ever used by the server and edge functions, never
--  by a browser, so it gets 60 seconds. Browsers (anon, authenticated)
--  keep their own limits. To undo:
--    alter role service_role reset statement_timeout; notify pgrst, 'reload config';
-- =====================================================================
alter role service_role set statement_timeout = '60s';
notify pgrst, 'reload config';
