-- Read only: every door style on the supplier tracker's Access lines, with the cores ordered
-- and how many lines. Safe to run twice (reads only).
select coalesce(jsonb_agg(x order by x->>'style'), '[]'::jsonb) as styles from (
  select jsonb_build_object('style', l->>'style', 'cores', string_agg(distinct coalesce(l->>'core', ''), ','), 'lines', count(*)) x
  from public.sup_access a, jsonb_array_elements(a.lines) l
  group by l->>'style') s;
