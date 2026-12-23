-- READ ONLY. Safe to run twice: it only reads. Supplier activity so far:
-- confirmations uploaded (who, when, result), Elmira logins and their last
-- sign in, and what the supplier has entered (dates, Ready To Ship, shipments).
select jsonb_build_object(
  'confirmations', (select coalesce(jsonb_agg(jsonb_build_object('po', o.po, 'sales_order', o.sales_order, 'kind', o.kind, 'file', c.file_name,
       'as', c.uploaded_as, 'name', c.uploaded_name, 'at', c.uploaded_at, 'level', c.result->>'level',
       'found', c.result->>'found', 'ordered', c.result->>'ordered') order by c.uploaded_at), '[]'::jsonb)
     from public.sup_confirmations c join public.sup_orders o on o.id = c.sup_order),
  'supplier_logins', (select coalesce(jsonb_agg(jsonb_build_object('supplier', p.supplier_name, 'created', u.created_at, 'last_sign_in', u.last_sign_in_at,
       'confirmed', u.email_confirmed_at is not null)), '[]'::jsonb)
     from public.profiles p join auth.users u on u.id = p.id where coalesce(p.supplier_name, '') <> ''),
  'dates_by_supplier', (select count(*) from public.sup_dates where entered_as = 'supplier'),
  'dates_by_staff', (select count(*) from public.sup_dates where entered_as in ('staff', 'admin')),
  'last_supplier_date', (select max(entered_at) from public.sup_dates where entered_as = 'supplier'),
  'ready_marked', (select count(*) from public.sup_orders where ready_at is not null),
  'orders_added_by_supplier', (select count(*) from public.sup_orders where source = 'supplier'),
  'shipments', (select count(*) from public.sup_shipments)
) as result;
