-- Read only check, safe to run twice: changes nothing. Which Access the server writes now.
select jsonb_build_object('server', (select to_jsonb(s) from public.access_write_server s), 'now', now()) as result;
