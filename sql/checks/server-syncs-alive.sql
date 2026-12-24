-- SAFE TO RUN TWICE. Read only (24 Dec): are the every minute server syncs still arriving?
-- Newest pull time of the installer sync and the cutting sync, and the time now.
select now() as now_utc,
       (select max(pulled_at) from public.install_jobs) as installer_sync_last,
       (select max(pulled_at) from public.cut_orders) as cutting_sync_last;
