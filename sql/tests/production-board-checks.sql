-- TEST ONLY. Run by production-board.sh against the throwaway database.
\set ON_ERROR_STOP 0
\pset footer off

insert into auth.users(id,email) values (md5('manufacturing')::uuid,'manufacturing@x.ca');
update profiles set name='manufacturing', role='manufacturing' where id=md5('manufacturing')::uuid;

\echo -- the server loads a snapshot (as the service key does)
set role service_role;
select production_board_load('[
 {"line_key":"cut|5054|Extra White","step":"cut","day":"2026-12-14","order_id":5054,"order_no":"5052","client":"SFD Gomez, 8336","sales_date":"2026-09-22","colour":"Extra White","colour_code":"","panels":19,"doors":12,"doors_done":9},
 {"line_key":"paint|5054|Extra White","step":"paint","day":"2026-12-16","order_id":5054,"order_no":"5052","client":"SFD Gomez, 8336","sales_date":"","colour":"Extra White","colour_code":"","panels":19,"doors":12,"doors_done":0},
 {"line_key":"cut|4000|Alabaster","step":"cut","day":"2026-11-01","order_id":4000,"order_no":"3999","client":"Very old","colour":"Alabaster","panels":2,"doors":2,"doors_done":2}
]'::jsonb, '[
 {"appt_id":9001,"truck":"GMC 1","kind":"Install","starts_at":"2026-12-14T08:30:00","minutes":240,"order_id":5054,"order_no":"5052","client":"Rhonda Gibson","town":"North York","what":"10 Swings","team":"Kevin Good","doors":12}
]'::jsonb, '2026-12-14', '2026-12-27', '["GMC 1","GMC 2","Ford","Muffin"]'::jsonb);
reset role;
\echo -- want: revision 1, 3 lines (old one older than a week before the window is kept on first load since it was just sent), 1 install
select revision, window_from, window_to, trucks from production_board_state;
select step, day, client, panels, doors, doors_done from production_board_lines order by day, step;

\echo -- a heartbeat moves last_seen only (want: revision still 1, heartbeat true)
set role service_role;
select production_board_load(null, null, null, null);
reset role;
select revision from production_board_state;

\echo -- a new snapshot replaces the window and clears lines over a week before it (want: only the paint line, 1 install moved to Ford)
set role service_role;
select production_board_load('[
 {"line_key":"paint|5054|Extra White","step":"paint","day":"2026-12-16","order_id":5054,"order_no":"5052","client":"SFD Gomez, 8336","colour":"Extra White","panels":19,"doors":12,"doors_done":4}
]'::jsonb, '[
 {"appt_id":9001,"truck":"Ford","kind":"Install","starts_at":"2026-12-15T08:30:00","minutes":240,"order_id":5054,"client":"Rhonda Gibson","town":"North York"}
]'::jsonb, '2026-12-14', '2026-12-27');
reset role;
select step, day, doors_done from production_board_lines order by day;
select truck, starts_at from production_board_installs;
select revision, trucks from production_board_state;

\echo -- a bad step is refused (want: violates check)
set role service_role;
select production_board_load('[{"line_key":"x","step":"sand","day":"2026-12-16","order_id":1}]'::jsonb, '[]'::jsonb, '2026-12-14', '2026-12-27');
reset role;

\echo -- what each login can see (want: admin user sales manufacturing installer 1; dealers and stranger 0)
do $$ declare n text; c int; begin
  foreach n in array array['admin','user','sales','manufacturing','installer','dealer','dadmin','cdealer','stranger'] loop
    perform set_config('request.jwt.claim.sub', md5(n)::text, false);
    set local role authenticated;
    select count(*) into c from production_board_lines;
    reset role;
    raise notice '% sees %', n, c;
  end loop; end $$;

\echo -- signed out sees nothing (want: permission denied three times)
set role anon;
select count(*) from production_board_lines; select count(*) from production_board_installs; select count(*) from production_board_state;
reset role;

\echo -- a signed in page may not load or change anything (want: permission denied twice)
set role authenticated; select set_config('request.jwt.claim.sub', md5('admin')::text, false);
select production_board_load(null, null, null, null);
delete from production_board_lines;
reset role;
