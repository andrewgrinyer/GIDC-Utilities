-- READ ONLY, safe to run twice. Receiving (21 Dec 2026): how the order lookup did on recent slips.
select (select count(*) from recv_orders) as open_orders,
       (select jsonb_agg(x) from (select id, to_char(received_at at time zone 'America/Toronto', 'MM-DD HH24:MI') as at, supplier, slip_no, po, client, order_no,
               received, backordered, damaged, state, note, read->>'po' as po_read, read->>'supplier' as sup_read,
               jsonb_array_length(coalesce(read->'lines','[]'::jsonb)) as lines_read, left(read->>'text', 700) as text_start
          from recv_slips order by id desc limit 12) x) as slips;
