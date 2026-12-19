-- =====================================================================
--  GIDC · Write To Access (dealer portal 2.33, 19 Dec 2026)
--
--  SAFE TO RUN TWICE. Every table, index, function and policy is created
--  with "if not exists" or "create or replace", or dropped first.
--
--  Andrew, 11 Dec 2026, map approved 19 Dec: an admin button on a portal
--  order that writes it straight into Access (customer, job and doors for
--  an outside dealer; only the doors for a Grinyer order, whose customer
--  and job are already there). The map is docs/dealer-order-to-access-map.md.
--
--  Supabase never touches Access. The portal puts the whole worked out
--  plan in a queue here; the program on SVR-GDDC (gidc-access-write.ps1,
--  through the access-write-sync edge function) takes one, saves it to a
--  file on the server, backs Access up and writes it locally in one
--  transaction (Andrew, 16 Dec: never over the internet), then reports
--  back here.
--
--  WHAT IS HERE
--    access_write_jobs      one row per press of Write Into Access: the
--                           plan, its status (queued, taken, written,
--                           refused, failed, cancelled), the server's
--                           message and what it made (Access ids).
--    access_dealer_details  each dealer's street, city, province and
--                           phone as Access holds them, read by the server
--                           off the dealer's last order there. The portal
--                           has no dealer addresses of its own.
--    can_write_access()     who may press it: admins. A list of who MAY.
--    gidc_access_write_queue(order, plan)   the portal's button.
--    gidc_access_write_cancel(job)          take it back while queued.
--    gidc_access_write_take()               the server takes the oldest
--                                           queued job (service role only).
--    gidc_access_write_done(job, status, message, result)
--                                           the server reports (service
--                                           role only); a written new
--                                           order is linked to its Access
--                                           job there and then.
--    gidc_access_dealer_details(rows)       the server's dealer list
--                                           (service role only).
-- =====================================================================

-- ---------- 1. the queue -------------------------------------------------
create table if not exists public.access_write_jobs (
  id            bigserial primary key,
  order_id      uuid not null references public.dealer_orders(id) on delete cascade,
  kind          text not null check (kind in ('new', 'doors')),
  plan          jsonb not null,
  status        text not null default 'queued'
                check (status in ('queued', 'taken', 'written', 'refused', 'failed', 'cancelled')),
  message       text,
  result        jsonb,
  requested_by  uuid default auth.uid(),
  requested_at  timestamptz not null default now(),
  taken_at      timestamptz,
  done_at       timestamptz
);
create index if not exists access_write_jobs_order on public.access_write_jobs (order_id, id desc);
-- one open job per order at a time
create unique index if not exists access_write_jobs_one_open
  on public.access_write_jobs (order_id) where status in ('queued', 'taken');
comment on table public.access_write_jobs is
  'Write To Access (portal 2.33): plans waiting for, or written by, the server program on SVR-GDDC.';

create table if not exists public.access_dealer_details (
  dealer_code       text primary key,
  street            text,
  city              text,
  province          text,
  phone             text,
  from_estimate_no  bigint,
  pulled_at         timestamptz not null default now()
);
comment on table public.access_dealer_details is
  'Each dealer''s street (no house number), city, province and phone, as on their last order in Access. Written by the server.';

alter table public.access_write_jobs enable row level security;
alter table public.access_dealer_details enable row level security;

-- ---------- 2. who may --------------------------------------------------
create or replace function public.can_write_access()
returns boolean language sql stable security definer set search_path = public as $$
  select public.is_admin()
$$;

drop policy if exists access_write_jobs_read on public.access_write_jobs;
create policy access_write_jobs_read on public.access_write_jobs
  for select using (public.can_write_access());
drop policy if exists access_dealer_details_read on public.access_dealer_details;
create policy access_dealer_details_read on public.access_dealer_details
  for select using (public.can_write_access());
-- nobody writes these tables directly: only through the functions below

-- ---------- 3. the portal's button ---------------------------------------
create or replace function public.gidc_access_write_queue(p_order uuid, p_plan jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare
  o public.dealer_orders%rowtype;
  k text := p_plan->>'kind';
  id bigint;
begin
  if not public.can_write_access() then
    raise exception 'Only Grinyer administrators can write an order into Access.';
  end if;
  select * into o from public.dealer_orders where dealer_orders.id = p_order;
  if not found then raise exception 'That order is not in the portal.'; end if;
  if coalesce(p_plan->>'order', '') <> p_order::text then
    raise exception 'The plan is for a different order.';
  end if;
  if k is null or k not in ('new', 'doors') then raise exception 'The plan has no kind.'; end if;
  if jsonb_typeof(p_plan->'lines') <> 'array' or jsonb_array_length(p_plan->'lines') = 0 then
    raise exception 'The plan has no doors.';
  end if;
  if jsonb_typeof(p_plan->'problems') = 'array' and jsonb_array_length(p_plan->'problems') > 0 then
    raise exception 'The plan still has things to fix.';
  end if;
  if exists (select 1 from public.access_write_jobs j where j.order_id = p_order and j.status = 'written') then
    raise exception 'This order has already been written into Access.';
  end if;
  if exists (select 1 from public.access_write_jobs j where j.order_id = p_order and j.status in ('queued', 'taken')) then
    raise exception 'This order is already waiting for the server.';
  end if;
  if k = 'new' and o.access_order_id is not null then
    raise exception 'This order is already linked to an Access job.';
  end if;
  if k = 'doors' and o.access_order_id is null then
    raise exception 'Link this order to its Access job first.';
  end if;
  if k = 'doors' and coalesce((p_plan->>'accessOrderId')::bigint, -1) <> o.access_order_id then
    raise exception 'The plan names a different Access job from the one this order is linked to.';
  end if;
  insert into public.access_write_jobs (order_id, kind, plan) values (p_order, k, p_plan)
  returning access_write_jobs.id into id;
  return id;
end $$;

create or replace function public.gidc_access_write_cancel(p_job bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.can_write_access() then raise exception 'Not allowed.'; end if;
  update public.access_write_jobs set status = 'cancelled', done_at = now(), message = 'Cancelled before the server took it'
   where id = p_job and status = 'queued';
  if not found then raise exception 'Too late: the server has it, or it is finished.'; end if;
end $$;

-- ---------- 4. the server's side (service role only) ----------------------
create or replace function public.gidc_access_write_take()
returns setof public.access_write_jobs language plpgsql security definer set search_path = public as $$
declare j public.access_write_jobs%rowtype;
begin
  -- a job the server took and never reported on (it stopped part way)
  -- is never retaken by itself: it is marked failed for a person to look at
  update public.access_write_jobs set status = 'failed', done_at = now(),
         message = 'The server took this and never reported back. Check Access before trying again.'
   where status = 'taken' and taken_at < now() - interval '15 minutes';
  select * into j from public.access_write_jobs where status = 'queued'
   order by id limit 1 for update skip locked;
  if not found then return; end if;
  update public.access_write_jobs set status = 'taken', taken_at = now() where id = j.id
  returning * into j;
  return next j;
end $$;

create or replace function public.gidc_access_write_done(p_job bigint, p_status text, p_message text, p_result jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare j public.access_write_jobs%rowtype;
begin
  if p_status not in ('written', 'refused', 'failed') then raise exception 'Unknown status %', p_status; end if;
  update public.access_write_jobs set status = p_status, message = left(p_message, 2000), result = p_result, done_at = now()
   where id = p_job
     and (status = 'taken'
          -- a late report (the connection dropped after Access was written) still counts
          or (status = 'failed' and message like 'The server took this and never reported back.%'))
  returning * into j;
  if not found then raise exception 'Job % is not waiting for a report.', p_job; end if;
  -- a new order now has its Access job: link it, as the Link button would
  if p_status = 'written' and j.kind = 'new' and (p_result->>'order_id') is not null then
    update public.dealer_orders
       set access_order_id = (p_result->>'order_id')::bigint,
           access_order_no = nullif(p_result->>'order_no', '')
     where id = j.order_id and access_order_id is null;
  end if;
end $$;

create or replace function public.gidc_access_dealer_details(p_rows jsonb)
returns int language plpgsql security definer set search_path = public as $$
declare n int := 0; r jsonb;
begin
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) loop
    if coalesce(r->>'dealer_code', '') = '' then continue; end if;
    insert into public.access_dealer_details (dealer_code, street, city, province, phone, from_estimate_no, pulled_at)
    values (r->>'dealer_code', r->>'street', r->>'city', r->>'province', r->>'phone',
            nullif(r->>'from_estimate_no', '')::bigint, now())
    on conflict (dealer_code) do update set street = excluded.street, city = excluded.city,
      province = excluded.province, phone = excluded.phone,
      from_estimate_no = excluded.from_estimate_no, pulled_at = now();
    n := n + 1;
  end loop;
  return n;
end $$;

revoke all on function public.gidc_access_write_queue(uuid, jsonb) from public, anon;
revoke all on function public.gidc_access_write_cancel(bigint) from public, anon;
grant execute on function public.gidc_access_write_queue(uuid, jsonb) to authenticated;
grant execute on function public.gidc_access_write_cancel(bigint) to authenticated;
revoke all on function public.gidc_access_write_take() from public, anon, authenticated;
revoke all on function public.gidc_access_write_done(bigint, text, text, jsonb) from public, anon, authenticated;
revoke all on function public.gidc_access_dealer_details(jsonb) from public, anon, authenticated;
grant execute on function public.gidc_access_write_take() to service_role;
grant execute on function public.gidc_access_write_done(bigint, text, text, jsonb) to service_role;
grant execute on function public.gidc_access_dealer_details(jsonb) to service_role;
