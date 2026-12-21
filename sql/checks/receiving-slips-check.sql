-- READ ONLY, safe to run twice. Receiving (21 Dec 2026): how the order lookup did on recent slips.
select id, received_at at time zone 'America/Toronto' as at, supplier, slip_no, po, client, order_no, received, backordered, damaged, state, note,
       read->>'po' as po_read, left(read->>'text', 400) as text_start, jsonb_array_length(coalesce(read->'lines','[]'::jsonb)) as lines_read
  from recv_slips order by id desc limit 25;
select count(*) as open_orders, count(*) filter (where last_name ~ '^[A-Z]{2,4} ') as dealer_orders from recv_orders;
select last_name, first_name, address1, order_no from recv_orders order by sales_date desc nulls last limit 40;
