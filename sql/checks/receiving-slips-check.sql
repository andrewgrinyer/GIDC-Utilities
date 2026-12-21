-- READ ONLY, safe to run twice. Receiving (21 Dec 2026): the open orders' names, for testing the order lookup.
select jsonb_agg(jsonb_build_object('access_order_id', access_order_id, 'order_no', order_no, 'last_name', last_name, 'first_name', first_name, 'address1', address1, 'sales_date', sales_date)) as orders from recv_orders;
