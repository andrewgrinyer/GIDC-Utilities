-- ====================================================================
--  HARDWARE: MATTE BLACK HINGES IN PLACE OF AGED BRONZE
--  Run this in the Supabase SQL editor, after supplies.sql.
--  Safe to run twice: the load is replaced with the same thing, and a
--  second pass finds no Aged Bronze hinge rows left to move.
-- ====================================================================
--
--  Andrew, 3 December 2026: "we supply matte black hinges in place of
--  the aged bronze". A job whose hardware is Aged Bronze now takes Black
--  hinges (the Black hinge items are the Matte Black ones), same size and
--  corner. Hinges only: finger pulls and flush bolts keep their finish.
--
--  1. The hourly load from Access changes Aged Bronze hinges to Black as
--     they arrive (the same change is in supplies.sql, so running that
--     again keeps it).
--  2. Rows already loaded are moved to Black now, added to any Black
--     row the same order already has.
--  The Aged Bronze hinge items stay on the list with whatever stock was
--  counted; nothing new is asked for them.
-- ====================================================================

do $$
begin
  if to_regclass('public.supply_schedule') is null then
    raise exception 'Run supplies.sql first. supply_schedule is not here yet.';
  end if;
end $$;

create or replace function public.supply_schedule_load(p_rows jsonb, p_keep_before date)
returns jsonb language plpgsql security definer set search_path = public as $$
declare removed int; added int;
begin
  if jsonb_typeof(p_rows) <> 'array' then raise exception 'rows must be a list'; end if;

  delete from supply_schedule s
   where s.need_on >= p_keep_before
      or s.access_order_id in (select (r->>'order_id')::int from jsonb_array_elements(p_rows) r);
  get diagnostics removed = row_count;

  -- Andrew, 3 December: Matte Black hinges are supplied in place of Aged
  -- Bronze, so a job asking for Aged Bronze hinges takes Black ones.
  -- Hinges only: finger pulls and flush bolts keep their finish.
  with r as (
    select (x->>'order_id')::int as o, x->>'uses' as u,
           case when x->>'uses' = 'hinge'
                then replace(coalesce(btrim(x->>'spec'), ''), 'finish=Aged Bronze', 'finish=Black')
                else coalesce(btrim(x->>'spec'), '') end as sp, x
      from jsonb_array_elements(p_rows) x
  ), a as (
    select o, u, sp, max(x->>'order_no') as order_no, max(x->>'job') as job,
           max((x->>'need_on')::date) as need_on,
           sum(coalesce((x->>'amount')::numeric, 0)) as amount
      from r group by o, u, sp
  ), c as (
    select o, u, sp, array_agg(v::numeric order by v::numeric desc) as cuts
      from r, jsonb_array_elements_text(coalesce(x->'cuts', '[]'::jsonb)) v
     group by o, u, sp
  )
  insert into supply_schedule (access_order_id, uses, spec, order_no, job, need_on, amount, cuts, pulled_at)
  select a.o, a.u, a.sp, a.order_no, a.job, a.need_on, a.amount, coalesce(c.cuts, '{}'), now()
    from a left join c on c.o = a.o and c.u = a.u and c.sp = a.sp
   where a.need_on is not null;
  get diagnostics added = row_count;

  return jsonb_build_object('removed', removed, 'added', added);
end $$;
revoke all on function public.supply_schedule_load(jsonb, date) from public, anon, authenticated;
do $$ begin
  execute 'grant execute on function public.supply_schedule_load(jsonb, date) to service_role';
exception when undefined_object then null;
end $$;

-- Rows already loaded: Aged Bronze hinges become Black, one statement.
with moved as (
  delete from public.supply_schedule
   where uses = 'hinge' and spec like '%finish=Aged Bronze%'
  returning access_order_id, uses, replace(spec, 'finish=Aged Bronze', 'finish=Black') as spec,
            order_no, job, need_on, amount, cuts, pulled_at
)
insert into public.supply_schedule (access_order_id, uses, spec, order_no, job, need_on, amount, cuts, pulled_at)
select access_order_id, uses, spec, max(order_no), max(job), min(need_on), sum(amount), '{}', max(pulled_at)
  from moved
 group by access_order_id, uses, spec
on conflict (access_order_id, uses, spec) do update
   set amount = public.supply_schedule.amount + excluded.amount,
       need_on = least(public.supply_schedule.need_on, excluded.need_on);

-- What is left asking for Aged Bronze hinges (should be none).
select count(*) as aged_bronze_hinge_rows_left
  from public.supply_schedule
 where uses = 'hinge' and spec like '%finish=Aged Bronze%';
