-- READ ONLY, safe to run twice. Receiving (21 Dec 2026): how the order lookup did on recent slips.
select (select count(*) from recv_orders) as open_orders,
       (select jsonb_agg(x) from (select access_order_id, order_no, last_name, first_name, address1, client, order_status, sales_date,
               (select jsonb_agg(jsonb_build_object('op', l->>'opening', 'type', l->>'type', 'w', l->>'order_w', 'h', l->>'order_h', 'st', l->>'status', 'n', jsonb_array_length(l->'panels'))) from jsonb_array_elements(lines) l) as lines
          from recv_orders where last_name ilike '%kend%' or first_name ilike '%kend%' or client ilike '%kend%') x) as kendall;
