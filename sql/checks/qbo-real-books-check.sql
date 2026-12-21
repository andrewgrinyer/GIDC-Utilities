-- READ ONLY check (safe to run twice, changes nothing): the newest QuickBooks
-- scan compared with what the invoices need (retail item names, dealer items
-- and dealer customers, tax codes, settings). No tokens are shown.
with s as (select scanned_at, env, result::jsonb as result from qbo_scan order by scanned_at desc limit 1),
items as (select lower(i->>'full') as fq, i->>'full' as shown from s, jsonb_array_elements(s.result->'items') i
          where coalesce((i->>'active')::boolean, true)),
cust as (select lower(c->>'name') as name, c->>'currency' as cur from s, jsonb_array_elements(s.result->'customers') c),
need_retail(n) as (values ('Closet'),('Credit Card Fee'),('Discount'),('GMD Doors:Astragal'),('GMD Doors:Barn Door Tracking'),
  ('GMD Doors:By Pass Door Track'),('GMD Doors:Door Disposal'),('GMD Doors:Installation'),('GMD Doors:Jamb/Trim'),('GMD Doors:Paint'),
  ('GMD Doors:Paint-Glass'),('GMD Doors:Pivot'),('GMD Doors:Pocket Door'),('GMD Doors:Re Stile'),('GMD Doors:Rerail'),
  ('GMD Doors:Router & Stop'),('Hardware:Barn Door Handle'),('Hardware:Bifold Knob'),('Hardware:Customer Supplied'),
  ('Hardware:Finger Pull'),('Hardware:Hinge'),('Hardware:Mag Catch'),('Hardware:Pocket Door Latch'),('Save The Tax Promotion'),
  ('Service Fee'),('GMD Doors:2 Panel Shaker'),('GMD Doors:1 Lite Privacy'),('GMD Doors:2 Panel Roman'),('GMD Doors:Flat Slab'),
  ('GDL Door Line:Bi-fold'),('GDL Door Line:Mirror By-Pass Set'),('GDL Door Line:Privacy ByPass Set'),('Tariff')),
dealer_items as (select distinct l->>'item' as n from dealer_invoices d, jsonb_array_elements(d.lines::jsonb) l
                 where d.created_at > now() - interval '120 days' and d.voided_at is null and coalesce(l->>'item','') <> ''),
door_names as (select distinct l->>'name' as n from jobs j, jsonb_array_elements((j.data->'qboInvoice'->'lines')::jsonb) l
               where l->>'kind' = 'door' and j.updated > now() - interval '60 days')
select json_build_object(
  'connection', (select json_agg(json_build_object('env', env, 'company', company_name, 'realm', realm_id, 'at', connected_at)) from qbo_connection),
  'scan', (select json_build_object('at', scanned_at, 'env', env, 'company', result->'company'->>'name', 'country', result->'company'->>'country',
            'prefs', (result->'preferences') - 'custom_fields' - 'tax', 'tax_prefs', result->'preferences'->'tax', 'counts', result->'counts') from s),
  'tax_codes', (select json_agg(t->>'name') from s, jsonb_array_elements(s.result->'tax_codes') t where coalesce((t->>'active')::boolean, true)),
  'terms', (select json_agg(t->>'name') from s, jsonb_array_elements(s.result->'terms') t),
  'retail_items_missing', (select json_agg(n) from need_retail where lower(n) not in (select fq from items)),
  'dealer_items_missing', (select json_agg(n) from dealer_items where lower(n) not in (select fq from items)),
  'dealer_customers', (select json_agg(json_build_object('name', x.customer, 'found', c.name is not null, 'currency', c.cur))
                        from (select distinct customer from dealer_invoices where created_at > now() - interval '120 days' and voided_at is null) x
                        left join cust c on c.name = lower(x.customer)),
  'door_styles', (select json_agg(json_build_object('style', n, 'gmd_item', exists(select 1 from items where fq = lower('GMD Doors:' || n)))) from door_names),
  'hardware_items', (select json_agg(shown) from items where fq like 'hardware:%'),
  'top_items', (select json_agg(shown) from items where fq not like '%:%'),
  'gmd_door_items', (select json_agg(shown) from items where fq like 'gmd doors:%'),
  'recent_invoices', (select json_agg(json_build_object('no', i->>'number', 'date', i->>'date', 'cur', i->>'currency', 'deposit', i->'deposit', 'template', i->'template'))
                       from (select jsonb_array_elements(result->'recent_invoices') i from s) z)
) as qbo;
