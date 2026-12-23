-- READ ONLY check (safe to run twice, changes nothing): Cleared for Packing
-- after Tools 3.39. Open pallets, whether cleared, and by whom. Names of
-- pallets only, no customers.
select p.name, p.cleared_at is not null as cleared, p.cleared_by, p.packed_at is not null as packed,
       (select count(*) from pallet_orders po where po.pallet_id = p.id) as orders,
       (select count(*) from pack_marks m where m.pallet_id = p.id and m.state = 'ok') as ticks
  from pallets p
 where p.closed_at is null
   and exists (select 1 from pallet_orders po join dealer_orders d on d.id = po.order_id
                where po.pallet_id = p.id and d.status::text <> 'shipped')
 order by p.built_on, p.name;
