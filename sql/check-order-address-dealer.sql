-- Read only. Safe to run twice (reads only).
select id, name, email from public.dealers where email ~* '\morder@grinyer\.ca\M';
