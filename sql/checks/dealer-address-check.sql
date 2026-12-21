-- READ ONLY. Safe to run twice. (Andrew 21 Dec: CLE Clark address "still blank")
-- Shows whether the recent CLE orders have a customer address (masked: digits
-- kept, letters shown as x), the dealer's own address columns in the portal,
-- what Access gave for CLE, and the last accept attempts.
select jsonb_build_object(
  'orders', (select jsonb_agg(jsonb_build_object('id', o.id, 'dealer', o.customer_name, 'ref_len', length(coalesce(o.order_ref,'')),
      'addr', regexp_replace(coalesce(o.customer_addr,'<null>'), '[a-z]', 'x', 'g'),
      'city_len', length(coalesce(o.customer_city,'')), 'status', o.status, 'access_order_id', o.access_order_id,
      'form_addr_keys', (select jsonb_agg(k) from jsonb_object_keys(coalesce(o.form,'{}'::jsonb)) k where k ilike '%addr%' or k ilike '%city%' or k ilike '%site%'),
      'updated', o.updated_at) order by o.created_at desc)
    from public.dealer_orders o where upper(coalesce(o.customer_name,'')) = 'CLE' and o.created_at > now() - interval '30 days'),
  'dealer_columns', (select jsonb_agg(column_name order by ordinal_position) from information_schema.columns where table_schema='public' and table_name='dealers'),
  'dealer_cle', (select to_jsonb(d) - 'logo' from public.dealers d where upper(d.slug) = 'CLE'),
  'access_details_cle', (select to_jsonb(a) from public.access_dealer_details a where a.dealer_code = 'CLE'),
  'jobs', (select jsonb_agg(jsonb_build_object('id', j.id, 'status', j.status, 'msg', left(regexp_replace(coalesce(j.message,''), '[a-z]', 'x', 'g'), 300), 'at', j.requested_at) order by j.id desc)
    from public.access_write_jobs j join public.dealer_orders o on o.id = j.order_id where upper(coalesce(o.customer_name,'')) = 'CLE')
) as result;
