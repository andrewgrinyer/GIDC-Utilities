-- READ ONLY check, safe to run twice: changes nothing. Did Access take the QC passed moves (Andrew 21 Dec 2026)?
select jsonb_pretty(jsonb_agg(x)) as found from (
  select m.access_order_id, m.state, l->>'status' as access, count(*) as doors
    from finish_marks m join cut_orders o using (access_order_id), jsonb_array_elements(o.lines) l
   where m.note = 'Office: QC tab moved to passed (Andrew 21 Dec)' and (l->>'id')::int = m.door_order_id
   group by 1, 2, 3 order by 1) x;
