-- READ ONLY, safe to run twice. Exact stock (22 Dec 2026): the Order Supplies lists and items as the page reads them (no names), to compare old and new stock numbers.
select jsonb_build_object(
  'cats', (select jsonb_agg(jsonb_build_object('code', code, 'name', name, 'po_prefix', po_prefix, 'sort', sort)) from supply_categories c),
  'suppliers', (select jsonb_agg(jsonb_build_object('id', id, 'name', name)) from supply_suppliers),
  'items', (select jsonb_agg(jsonb_build_object('id', id, 'c', category, 'n', shop_name, 'un', unit, 'u', uses, 'sp', spec, 'per', per_unit, 'w', waste_pct,
      'min', warn_qty, 'std', standard_order, 'step', order_step, 'pk', pack_name, 'pr', price, 's', sort, 'sup', supplier_id)) from supply_items i)
)::text as dump;
