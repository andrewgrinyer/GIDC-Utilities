-- SAFE TO RUN TWICE. Read only (Andrew 24 Dec, Phase 1 jambs): what the Quotation Utility jamb sheet holds on
-- recent sold jobs, and what Access has for the same openings.
with js as (
  select j.id, j.access_order_no, j.updated, op
    from jobs j, jsonb_array_elements(coalesce(j.data->'openings', '[]'::jsonb)) op
   where j.access_order_no is not null and op->>'cond' = 'Rough Opening'
   order by j.updated desc nulls last limit 30)
select js.access_order_no, op->>'number' as n, op->>'location' as loc, op->>'jambW' as jamb_w, op->>'swingDir' as swing,
       op->>'hingeMatch' as hinge_match, op->>'existingType' as existing, op->>'w' as w, op->>'h' as h,
       (select string_agg(k, ',') from jsonb_object_keys(op) k) as op_keys,
       (select o->'v'->>'doorType' from jsonb_array_elements(op->'options') o where (o->>'include')::boolean limit 1) as door_type,
       (select o->'v'->>'productType' from jsonb_array_elements(op->'options') o where (o->>'include')::boolean limit 1) as product,
       (select l->>'jamb' || ' / ' || coalesce(l->>'jamb_thick','') || ' / ' || coalesce(l->>'order_w','') || 'x' || coalesce(l->>'order_h','')
          from cut_orders c, jsonb_array_elements(c.lines) l where c.order_no = js.access_order_no and l->>'opening' = op->>'number' limit 1) as access_jamb_thick_size
  from js;
