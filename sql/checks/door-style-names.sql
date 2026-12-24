-- SAFE TO RUN TWICE. Read only (Andrew 24 Dec): every door style on signed sales contracts
-- (Quotation Utility job.portalLines) with how many lines use it, so the jamb drawing's shaker
-- stile and rail rule can be checked against real names.
select coalesce(nullif(l->>'doorStyle', ''), '(none)') as style, count(*) as lines,
       string_agg(distinct coalesce(l->>'doorType', ''), ', ') as types
  from jobs j, jsonb_array_elements(coalesce(j.data->'portalLines'->'lines', '[]'::jsonb)) l
 group by 1 order by 2 desc;
