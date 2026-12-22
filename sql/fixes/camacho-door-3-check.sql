-- READ ONLY check, safe to run twice: changes nothing.
-- Andrew 22 Dec 2026: "Camacho door 3 needs to go back to QC".
-- Find every Camacho order on the shop screens, door 3's line and doors,
-- their Finishing marks, door history, pallets and what the server wrote.
with o as (select * from cut_orders where client ~* 'camacho' or order_no ~* 'camacho')
select jsonb_pretty(jsonb_build_object(
  'orders', (select jsonb_agg(jsonb_build_object('access_order_id', o.access_order_id, 'order_no', o.order_no, 'client', o.client,
               'order_status', o.order_status, 'cut_date', o.cut_date,
               'lines', (select jsonb_agg(jsonb_build_object('line', l->>'id', 'opening', l->>'opening', 'type', l->>'type', 'gdl', l->>'gdl',
                          'status', l->>'status', 'location', l->>'location',
                          'panels', (select jsonb_agg(jsonb_build_object('id', p->>'id', 'number', p->>'number', 'position', p->>'position',
                                     'stage', finish_stage((p->>'id')::int)))
                                     from jsonb_array_elements(coalesce(l->'panels','[]'::jsonb)) p)))
                         from jsonb_array_elements(o.lines) l))) from o),
  'marks', (select jsonb_agg(jsonb_build_object('id', m.id, 'order', m.access_order_id, 'line', m.door_order_id, 'panel', m.panel_id,
               'step', m.step, 'state', m.state, 'how', m.how, 'by', m.by_name, 'made', m.made_at, 'note', m.note) order by m.panel_id, m.made_at)
             from finish_marks m where m.access_order_id in (select access_order_id from o)),
  'writes', (select jsonb_agg(to_jsonb(w)) from door_status_writes w where w.access_order_id in (select access_order_id from o)),
  'history', (select jsonb_agg(jsonb_build_object('id', h.id, 'at', h.at, 'by', h.by_name, 'station', h.station, 'action', h.action, 'undo', h.undo,
               'line', h.door_order_id, 'panel', h.panel_id, 'from', h.status_from, 'to', h.status_to, 'note', h.note) order by h.at)
             from door_history h where h.access_order_id in (select access_order_id from o)),
  'portal', (select jsonb_agg(jsonb_build_object('id', d.id, 'customer', d.customer_name, 'access_order_id', d.access_order_id, 'status', to_jsonb(d)->>'status'))
             from dealer_orders d where d.customer_name ~* 'camacho' or d.access_order_id in (select access_order_id from o)),
  'pallets', (select jsonb_agg(jsonb_build_object('pallet', p.id, 'packed_at', p.packed_at, 'order', po.order_id))
             from pallets p join pallet_orders po on po.pallet_id = p.id join dealer_orders d on d.id = po.order_id
            where d.customer_name ~* 'camacho' or d.access_order_id in (select access_order_id from o)),
  'pack_marks', (select jsonb_agg(to_jsonb(k)) from pack_marks k
            where (to_jsonb(k)->>'panel_id') in (select p->>'id' from o, jsonb_array_elements(o.lines) l, jsonb_array_elements(coalesce(l->'panels','[]'::jsonb)) p))
)) as found;
