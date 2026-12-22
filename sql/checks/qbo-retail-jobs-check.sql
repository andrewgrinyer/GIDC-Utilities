-- READ ONLY check (safe to run twice, changes nothing): recent sold Quotation
-- Utility jobs linked to Access, to pick one for a QuickBooks retail sample.
select json_build_object('id', j.id, 'order', j.access_order_no, 'status', j.access_status,
  'sold_on', a.sold_on, 'signed', j.data->'signed'->>'at', 'opt', j.data->'signed'->>'opt',
  'stt', j.data->>'docType', 'len', length(j.data::text), 'cells', j.data ? 'invoiceCells') as job
  from jobs j left join access_customers a on a.estimate_id = j.access_estimate_id
 where j.access_order_no is not null and j.data->'signed'->>'at' is not null
 order by a.sold_on desc nulls last limit 12;
