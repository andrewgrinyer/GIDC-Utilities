-- =====================================================================
--  GIDC  ·  Why are today's dealer orders still Under Review? (21 Dec 2026)
--  READ ONLY. Safe to run twice. Changes nothing.
--  Every portal order still under review, with its link to Access and
--  any Access dealer order with a matching surname.
-- =====================================================================
select o.order_ref, o.status::text as status, o.submitted_at, o.access_order_no,
       o.access_order_id, o.access_status_id, o.access_synced_at,
       public.gidc_order_key(o.*) as portal_key,
       (select json_agg(json_build_object('order_id', a.order_id, 'tag', a.tag,
                'last_name', a.last_name, 'street', a.street_number,
                'status_id', a.order_status_id, 'key',
                public.gidc_match_key(a.tag, a.last_name, a.street_number),
                'maps_to', (select m.portal_status from public.access_status_map m
                             where m.order_status_id = a.order_status_id)))
          from public.access_dealer_orders a
         where upper(a.last_name) like '%' || upper(split_part(split_part(o.order_ref, ',', 1), ' ', 1)) || '%'
            or (o.access_order_id is not null and a.order_id = o.access_order_id)) as access_rows
  from public.dealer_orders o
 where o.status::text in ('under_review', 'submitted')
 order by o.submitted_at desc nulls last;
