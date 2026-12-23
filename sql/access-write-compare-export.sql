-- =====================================================================
--  GIDC · dealer order to Access, step 4: portal side of the size check
--  READ ONLY. Changes nothing. Safe to run twice (or any number of times).
--
--  Lists the most recent 60 dealer portal orders that are linked to an
--  Access job, with their door lines exactly as the portal holds them.
--  No customer name, address or price is selected.
--
--  Run in Supabase, SQL Editor. Then press Export (or Download) and
--  choose CSV, and send that file back in the chat.
-- =====================================================================
select o.id,
       o.access_order_id,
       o.access_order_no,
       o.status,
       o.split_part,
       o.created_at::date as made,
       o.form -> 'rows'   as lines
  from public.dealer_orders o
 where o.access_order_id is not null
   and jsonb_array_length(coalesce(o.form -> 'rows', '[]'::jsonb)) > 0
 order by o.created_at desc
 limit 60;
