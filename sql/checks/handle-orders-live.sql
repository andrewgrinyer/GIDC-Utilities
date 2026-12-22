-- READ ONLY. Safe to run twice: it only reads. Handle orders loaded by the
-- server sync, and what the staff page call returns. One statement.
select jsonb_build_object(
  'handles_rows', (select count(*) from public.sup_access where kind = 'handles'),
  'handles_sent', (select count(*) from public.sup_access where kind = 'handles' and sent),
  'handles_no_vendor', (select count(*) from public.sup_access where kind = 'handles' and vendor is null),
  'handle_lines', (select coalesce(sum(jsonb_array_length(lines)), 0) from public.sup_access where kind = 'handles'),
  'doors_rows', (select count(*) from public.sup_access where kind = 'doors'),
  'settings', (select jsonb_agg(vendor || '/' || kind || '/' || company) from public.sup_settings),
  'last_seen', (select last_seen from public.sup_state where id = 1)) as result;
