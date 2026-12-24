-- SAFE TO RUN TWICE. Read only (Andrew 24 Dec): every door style name on cut orders, with how many
-- panels use it, so the installer jamb drawing can tell shaker stile and rail doors (tighter jamb minimum).
select coalesce(nullif(p->>'style', ''), '(none)') as style, count(*) as panels,
       string_agg(distinct coalesce(l->>'type', ''), ', ') as types
  from cut_orders c, jsonb_array_elements(c.lines) l, jsonb_array_elements(coalesce(l->'panels', '[]')) p
 group by 1 order by 2 desc;
