-- =====================================================================
--  GIDC · Grinyer orders: Placed By is the Quotation Utility user (19 Dec 2026)
--
--  SAFE TO RUN TWICE. Only orders still saying "Measurement app" change;
--  after the first run none do.
--
--  Andrew 19 Dec: "where it says placed by measurement app, it should say the
--  user who was logged into the measurement app". The job's owner is the
--  person signed in to the Quotation Utility who made it.
-- =====================================================================
update public.dealer_orders o
   set created_by_name = coalesce(nullif(trim(j.owner_name), ''),
                                  nullif(trim((select p.name from public.profiles p where p.id = j.owner)), ''),
                                  o.created_by_name)
  from public.measurement_portal_orders m
  join public.jobs j on j.id = m.job_id
 where m.order_id = o.id
   and o.created_by_name = 'Measurement app'
returning o.order_ref, o.created_by_name;
