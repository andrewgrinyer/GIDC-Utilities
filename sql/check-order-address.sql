-- Read only: every place order@grinyer.ca is still written. Safe to run twice (reads only).
-- Every place order@grinyer.ca is still written. No rows = all clear.
select c.table_schema || '.' || c.table_name as "table",
       c.column_name as "column",
       (xpath('/row/n/text()',
          query_to_xml(format('select count(*) as n from %I.%I where %I::text ~* %L',
                              c.table_schema, c.table_name, c.column_name,
                              '\morder@grinyer\.ca\M'), false, true, '')))[1]::text::int as "rows with order@"
  from information_schema.columns c
  join information_schema.tables t
    on t.table_schema = c.table_schema and t.table_name = c.table_name
   and t.table_type = 'BASE TABLE'
 where c.table_schema in ('public', 'auth')
   and c.data_type in ('text', 'character varying', 'character', 'json', 'jsonb', 'ARRAY')
   and (xpath('/row/n/text()',
          query_to_xml(format('select count(*) as n from %I.%I where %I::text ~* %L',
                              c.table_schema, c.table_name, c.column_name,
                              '\morder@grinyer\.ca\M'), false, true, '')))[1]::text::int > 0
 order by 1, 2;
