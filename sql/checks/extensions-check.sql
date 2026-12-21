-- READ ONLY check (safe to run twice, changes nothing): which extensions are on
-- (pg_net and pg_cron would let the database call an edge function on a timer).
select json_agg(json_build_object('name', name, 'installed', installed_version)) as ext
  from pg_available_extensions where name in ('pg_net', 'pg_cron', 'http', 'supabase_vault');
