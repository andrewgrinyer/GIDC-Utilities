-- SAFE TO RUN TWICE. Read only (Andrew 24 Dec): any Order Supplies item that is shims, and the Install Supplies list.
select i.id, i.category, i.shop_name, i.supplier_item, i.unit, i.uses, i.spec, i.per_unit, i.warn_qty, i.standard_order,
       i.order_step, i.pack_name, s.name as supplier
  from public.supply_items i left join public.supply_suppliers s on s.id = i.supplier_id
 where i.category = 'install' or i.shop_name ~* 'shim' or coalesce(i.supplier_item, '') ~* 'shim'
 order by i.category, i.sort, i.shop_name;
