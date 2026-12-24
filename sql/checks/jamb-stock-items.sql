-- SAFE TO RUN TWICE. Read only (Andrew 24 Dec, jamb stock): which Order Supplies items are jambs,
-- with supplier, warn level, standard order, uses (what takes them off today) and the last count.
select i.id, i.category, i.shop_name, i.supplier_item, i.spec, i.unit, i.uses, i.per_unit, i.waste_pct,
       i.warn_qty, i.standard_order, i.order_step, i.pack_name, i.price, i.taken_step,
       s.name as supplier, s.email as supplier_email,
       (select row_to_json(c) from (select * from public.supply_counts c where c.item_id = i.id
          order by c.counted_on desc, c.created_at desc limit 1) c) as last_count,
       (select count(*) from public.supply_schedule ss where ss.uses = i.uses and i.uses is not null) as schedule_rows
  from public.supply_items i
  left join public.supply_suppliers s on s.id = i.supplier_id
 where i.shop_name ~* 'jamb|jam\M' or coalesce(i.supplier_item,'') ~* 'jamb' or coalesce(i.spec,'') ~* 'jamb'
 order by i.category, i.sort, i.shop_name;
