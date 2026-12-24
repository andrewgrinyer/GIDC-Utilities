-- ====================================================================
--  CHECK: EVERY PUBLIC TABLE WITH ROWS THAT SAY "RASARIO"
--  SAFE TO RUN TWICE: it only reads, and changes nothing.
--  Andrew 20 Dec 2026: Rosario is right, Rasario is the typo.
-- ====================================================================
select table_name,
  (xpath('/row/n/text()', query_to_xml(format(
     'select count(*) as n from public.%I x where to_jsonb(x)::text ilike ''%%rasario%%''', table_name), false, true, '')))[1]::text::int as rasario_rows
from information_schema.tables
where table_schema = 'public' and table_type = 'BASE TABLE'
order by 2 desc, 1;
