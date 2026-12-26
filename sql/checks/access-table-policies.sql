-- READ ONLY check. SAFE TO RUN TWICE (changes nothing).
-- Who has access to what (26 Dec 2026): every live row rule (public and storage),
-- compacted, so the table can say who can see and who can change each kind of data.
select coalesce(jsonb_agg(array[permissive, schemaname || '.' || tablename, cmd, array_to_string(roles, '/'),
         regexp_replace(coalesce(qual, ''), '\s+', ' ', 'g'),
         regexp_replace(coalesce(with_check, ''), '\s+', ' ', 'g')] order by schemaname, tablename, cmd), '[]') as policies
  from pg_policies where schemaname in ('public', 'storage');
