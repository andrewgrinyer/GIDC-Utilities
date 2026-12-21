-- READ ONLY, safe to run twice. Receiving (21 Dec 2026): how the order lookup did on recent slips.
select (select count(*) from recv_orders) as open_orders,
       (select jsonb_agg(x) from (select id, po, client, read->>'text' as text, lines
          from recv_slips order by id desc limit 5) x) as slips;
