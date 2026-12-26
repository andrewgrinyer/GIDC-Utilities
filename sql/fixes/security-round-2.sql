-- SAFE TO RUN TWICE. Security review 25 Dec 2026, round 2.
-- A login that is cut off (profiles.active = false) loses Final Measure and
-- change order access too, like every other helper. Same text as live
-- otherwise (read 26 Dec). is_measure_tech is left alone on purpose: it only
-- LIMITS measure techs, so it must keep catching cut off ones.
-- UNDO: run the same three functions without "coalesce(p.active, true) and".

create or replace function public.can_final_measure()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid() and coalesce(p.active, true) and (p.role = 'admin' or p.measure_tech))
$$;
revoke all on function public.can_final_measure() from public, anon;
grant execute on function public.can_final_measure() to authenticated;

create or replace function public.can_decide_change_orders()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid() and coalesce(p.active, true) and (p.role = 'admin' or p.change_order))
$$;
revoke all on function public.can_decide_change_orders() from public, anon;
grant execute on function public.can_decide_change_orders() to authenticated;

create or replace function public.can_see_change_orders()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid() and coalesce(p.active, true) and (p.role in ('admin', 'user', 'sales') or p.change_order))
$$;
revoke all on function public.can_see_change_orders() from public, anon;
grant execute on function public.can_see_change_orders() to authenticated;

select jsonb_object_agg(p.proname, p.prosrc ~ 'active') as has_active_check
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.proname in ('can_final_measure','can_decide_change_orders','can_see_change_orders');
