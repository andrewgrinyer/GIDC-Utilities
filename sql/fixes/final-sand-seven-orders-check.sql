-- READ ONLY check, safe to run twice: changes nothing.
-- Andrew 21 Dec 2026: find the seven orders to move to Final Sanded and show
-- each door line, whether it is GDL, its Access status and each door's last Finishing mark.
with o as (
  select * from cut_orders
   where client ~* '(caruso|coulson|king|brussaart|dalton|quinn|benech)'
)
select jsonb_pretty(coalesce(jsonb_agg(jsonb_build_object(
  'order', o.access_order_id, 'no', o.order_no, 'client', o.client, 'cut', o.cut_date, 'status', o.order_status,
  'lines', (select jsonb_agg(jsonb_build_object(
      'line', l->>'id', 'op', l->>'opening', 'type', l->>'type', 'gdl', l->>'gdl', 'access', l->>'status',
      'panels', (select jsonb_agg(jsonb_build_object('id', p->>'id',
          'last', (select m.step || ':' || m.state from finish_marks m where m.panel_id = (p->>'id')::int and m.state <> 'undone'
                    order by m.made_at desc, m.id desc limit 1)))
                 from jsonb_array_elements(coalesce(l->'panels','[]'::jsonb)) p)))
     from jsonb_array_elements(o.lines) l)) order by o.client), '[]'::jsonb)) as found
from o;
