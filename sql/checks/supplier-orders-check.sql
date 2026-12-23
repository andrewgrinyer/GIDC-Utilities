-- READ ONLY check of the Supplier Door Orders tables. Safe to run twice: it only reads.
select jsonb_build_object(
  'orders', (select count(*) from public.sup_orders),
  'sheet_orders', (select count(*) from public.sup_orders where source = 'sheet'),
  'dates', (select count(*) from public.sup_dates),
  'pending_dates', (select count(*) from public.sup_dates where status = 'pending'),
  'moves', (select count(*) from public.sup_moves),
  'access_orders', (select count(*) from public.sup_access),
  'access_sent', (select count(*) from public.sup_access where sent),
  'state', (select to_jsonb(s) from public.sup_state s),
  'settings', (select jsonb_agg(to_jsonb(v)) from public.sup_settings v),
  'erdman', (select jsonb_agg(jsonb_build_object('order_no', order_no, 'arrival', arrival, 'cut', cut, 'doors', doors)) from public.sup_access where po = 'SFD ERDMAN 8764'),
  'supplier_logins', (select jsonb_agg(jsonb_build_object('name', p.name, 'supplier_name', p.supplier_name, 'active', p.active, 'role', p.role,
      'vendor', (select v.vendor from public.sup_settings v where regexp_replace(lower(p.supplier_name), '\s+', '', 'g') = regexp_replace(lower(coalesce(v.company, v.vendor)), '\s+', '', 'g'))))
      from public.profiles p where coalesce(btrim(p.supplier_name), '') <> ''),
  'unmatched_sheet', (select jsonb_agg(o.po) from public.sup_orders o where not exists (select 1 from public.sup_access a where upper(a.po) = upper(o.po)))
) as result;
