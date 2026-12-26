-- =====================================================================
--  GIDC · Door statuses from Finishing and Packing into Access (19 Dec 2026)
--
--  SAFE TO RUN TWICE. Every table and function is created with
--  "if not exists" or "create or replace".
--  Needs sql/cutting.sql, sql/finishing.sql and sql/packing.sql first.
--
--  Andrew, 19 Dec 2026, approved the mapping:
--    Finishing  sand        -> Initial Sanded
--               prime       -> Primed
--               final_sand  -> Final Sanded
--               paint       -> Painted
--               qc_pass     -> Final QC Completed
--               qc_repaint  -> Repaint (Doors Rejected)
--               qc_hold     -> Quality Hold
--               size_hold   -> Quality Hold (size check at Initial Sand, Andrew 26 Dec)
--               qc_back     -> Painted (Tools 3.96: sent back from the Passed tab;
--                              the server moves it back because Access still
--                              shows the Final QC Completed it wrote)
--    Packing    a dealer pallet fully checked (pallets.packed_at) -> Ready for Install
--  A door line moves only once every door on it has reached the step
--  (Repaint and Hold: any door). Forward only, except Undo, Repaint, Hold.
--  Cutting's own Cut write stays in cut_pending / cut_report.
--
--  This file only says what each line SHOULD be. The server program
--  (powershell/gidc-cutting-sync.ps1) compares that with Access, downloads
--  the list to a file on the server first, and writes Access locally in one
--  transaction (Andrew, 16 and 19 Dec), then reports back here.
--
--  WHAT IS HERE
--    door_status_writes     what the server last wrote on each line, and what
--                           Access had before (so Undo can put it back, and
--                           a line the office moved by hand is never moved
--                           back by mistake).
--    door_status_targets()  server only: per line, what it should be now.
--    door_status_report()   server only: what was written.
-- =====================================================================

create table if not exists public.door_status_writes (
  door_order_id   integer primary key,
  access_order_id integer not null,
  status_id       integer not null,       -- what the server last wrote
  old_status      integer,                -- what Access had before the first write
  source          text,                   -- finishing or packing
  written_at      timestamptz not null default now()
);
alter table public.door_status_writes enable row level security;
revoke all on public.door_status_writes from anon, authenticated;

-- the target of every line that Finishing or Packing has touched
create or replace function public.door_status_targets()
returns jsonb language sql stable security definer set search_path = public as $$
  with lines as (
    select o.access_order_id, (l->>'id')::int as line,
           array(select (p->>'id')::int from jsonb_array_elements(l->'panels') p) as panels
      from cut_orders o, jsonb_array_elements(o.lines) l
     where jsonb_array_length(coalesce(l->'panels', '[]'::jsonb)) > 0   -- 20 Dec: GDL lines (bump stops only) never get a status
  ),
  last_mark as (
    select distinct on (panel_id) panel_id, step
      from finish_marks where state <> 'undone'
     order by panel_id, made_at desc, id desc
  ),
  per_line as (
    select ln.access_order_id, ln.line, cardinality(ln.panels) as doors,
           count(m.panel_id) as marked,
           bool_or(m.step in ('qc_hold','size_hold')) as hold,
           bool_or(m.step = 'qc_repaint') as repaint,
           min(case m.step when 'sand' then 1 when 'prime' then 2 when 'final_sand' then 3
                           when 'paint' then 4 when 'qc_pass' then 5 when 'qc_repaint' then 2
                           when 'qc_back' then 4 end) as low
      from lines ln left join last_mark m on m.panel_id = any (ln.panels)
     group by ln.access_order_id, ln.line, ln.panels
  ),
  packed as (
    select distinct d.access_order_id
      from pallets p join pallet_orders po on po.pallet_id = p.id join dealer_orders d on d.id = po.order_id
     where p.packed_at is not null and d.access_order_id is not null
  ),
  t as (
    select pl.access_order_id, pl.line,
           case
             when pk.access_order_id is not null then 'Ready for Install'
             when pl.hold then 'Quality Hold'
             when pl.repaint then 'Repaint (Doors Rejected)'
             when pl.doors > 0 and pl.marked = pl.doors then
               case pl.low when 1 then 'Initial Sanded' when 2 then 'Primed' when 3 then 'Final Sanded'
                           when 4 then 'Painted' when 5 then 'Final QC Completed' end
           end as target,
           case when pk.access_order_id is not null then 'packing' else 'finishing' end as source
      from per_line pl left join packed pk on pk.access_order_id = pl.access_order_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'order_id', t.access_order_id, 'line', t.line, 'target', t.target, 'source', t.source,
           'last_written', w.status_id, 'old_status', w.old_status,
           'marks', (select coalesce(jsonb_agg(f.id), '[]'::jsonb) from finish_marks f
                      where f.door_order_id = t.line and f.state = 'new'))
           order by t.line), '[]'::jsonb)
    from t left join door_status_writes w on w.door_order_id = t.line
   where t.target is not null or w.door_order_id is not null;
$$;

-- p_results: [{ line, order_id, state: written|reverted|nothing|error, status_id, old_status, source, note, marks: [ids] }]
create or replace function public.door_status_report(p_results jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb; n int := 0;
begin
  for r in select * from jsonb_array_elements(coalesce(p_results, '[]'::jsonb)) loop
    if r->>'state' = 'written' then
      insert into door_status_writes (door_order_id, access_order_id, status_id, old_status, source, written_at)
      values ((r->>'line')::int, (r->>'order_id')::int, (r->>'status_id')::int, nullif(r->>'old_status','')::int, r->>'source', now())
      on conflict (door_order_id) do update set status_id = excluded.status_id, source = excluded.source, written_at = now();
    elsif r->>'state' = 'reverted' then
      delete from door_status_writes where door_order_id = (r->>'line')::int;
    end if;
    update finish_marks set state = case r->>'state' when 'error' then 'error' when 'written' then 'written' else 'nothing' end,
                            written_at = now()
     where id in (select (x)::bigint from jsonb_array_elements_text(coalesce(r->'marks', '[]'::jsonb)) x) and state = 'new';
    n := n + 1;
  end loop;
  if n > 0 then
    update finish_state set revision = revision + 1, changed_at = now() where id = 1;
    update cut_state set revision = revision + 1, changed_at = now() where id = 1;
  end if;
  return jsonb_build_object('reported', n);
end $$;

do $$
declare f text;
begin
  foreach f in array array['door_status_targets()', 'door_status_report(jsonb)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
    begin execute 'grant execute on function public.' || f || ' to service_role';
    exception when undefined_object then null; end;
  end loop;
end $$;

notify pgrst, 'reload schema';
