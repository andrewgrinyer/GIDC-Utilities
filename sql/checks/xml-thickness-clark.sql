-- CHECK: ORDERED THICKNESS AGAINST THE PROLINER XML THICKNESS (CLE Clark, 21 Dec 2026)
-- SAFE TO RUN TWICE: it only reads, and changes nothing.
with o as (
  select o.*, d.name as dealer
  from dealer_orders o left join dealers d on d.id = o.dealer_id
  where (to_jsonb(o)::text ilike '%clark%' or to_jsonb(d)::text ilike '%clark%')
)
select o.id, o.status, o.order_ref, o.customer_name, o.dealer, o.created_at,
       r->>'opening' as opening, r->>'doorType' as door_type,
       r->>'productType' as product_type, r->>'xmlThick' as xml_thick,
       r->>'fromXml' as from_xml
from o
cross join lateral jsonb_array_elements(coalesce(o.form->'rows','[]'::jsonb)) r
order by o.created_at desc
limit 80;
