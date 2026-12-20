-- READ ONLY check (safe to run twice, changes nothing): the QuickBooks
-- connection (no tokens) and the newest scan, summarised.
select json_build_object(
  'connection', (select json_agg(json_build_object('env', env, 'company', company_name, 'realm', realm_id,
                   'connected_at', connected_at, 'refresh_expires', refresh_expires)) from qbo_connection),
  'scans', (select count(*) from qbo_scan),
  'latest', (select json_build_object('at', s.scanned_at, 'env', s.env, 'company', s.result->'company',
       'prefs', s.result->'preferences', 'counts', s.result->'counts',
       'items', s.result->'items', 'tax_codes', s.result->'tax_codes', 'tax_rates', s.result->'tax_rates',
       'terms', s.result->'terms', 'projects', s.result->'projects',
       'customers', (select json_agg(json_build_object('name', c->>'name', 'currency', c->>'currency')) from jsonb_array_elements(s.result->'customers') c),
       'invoice_sample', s.result->'recent_invoices'->0)
     from qbo_scan s order by s.scanned_at desc limit 1)) as qbo;
