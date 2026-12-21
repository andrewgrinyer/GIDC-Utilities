-- CHECK: ORDERED THICKNESS AGAINST THE PROLINER XML THICKNESS (CLE Clark, 21 Dec 2026)
-- SAFE TO RUN TWICE: it only reads, and changes nothing.
select o.id, o.status, o.order_ref, o.customer_name, d.name as dealer,
       r->>'opening' as opening, r->>'doorType' as door_type,
       r->>'productType' as product_type, r->>'xmlThick' as xml_thick,
       r->>'xmlOpen' as xml_open, r->>'fromXml' as from_xml
from dealer_orders o
left join dealers d on d.id = o.dealer_id
cross join lateral jsonb_array_elements(coalesce(o.form->'rows','[]'::jsonb)) r
where o.customer_name ilike '%clark%'
order by o.created_at desc, (r->>'opening');
