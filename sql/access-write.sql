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
--    access_write_server / gidc_access_write_seen(target)
--                                           what the server writes to now
--                                           (test, live or nowrite).
--    gidc_access_write_test_only()          orders written into the TEST
--                                           copy and never into live.
--    gidc_access_write_to_live(order)       queue one of those for live
--                                           Access with its accepted plan
--                                           (only once the server is live).
-- =====================================================================

-- ---------- 1. the queue -------------------------------------------------
create table if not exists public.access_write_jobs (
  id            bigserial primary key,
  order_id      uuid not null references public.dealer_orders(id) on delete cascade,
  kind          text not null,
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
-- 'split' (Part 2 of a split order) added 19 Dec: the check is set here so a rerun updates it
-- 'replace' (Accept the Changes, Andrew 20 Dec): rewrite the door lines of an order
-- already in Access; its preview reports 'previewed' (nothing written)
alter table public.access_write_jobs drop constraint if exists access_write_jobs_kind_check;
alter table public.access_write_jobs add constraint access_write_jobs_kind_check check (kind in ('new', 'doors', 'split', 'replace'));
alter table public.access_write_jobs drop constraint if exists access_write_jobs_status_check;
alter table public.access_write_jobs add constraint access_write_jobs_status_check
  check (status in ('queued', 'taken', 'written', 'previewed', 'refused', 'failed', 'cancelled'));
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
  if k is null or k not in ('new', 'doors', 'split', 'replace') then raise exception 'The plan has no kind.'; end if;
  if jsonb_typeof(p_plan->'lines') <> 'array' or jsonb_array_length(p_plan->'lines') = 0 then
    raise exception 'The plan has no doors.';
  end if;
  if jsonb_typeof(p_plan->'problems') = 'array' and jsonb_array_length(p_plan->'problems') > 0 then
    raise exception 'The plan still has things to fix.';
  end if;
  -- a write into the TEST copy (result.target = 'test', Andrew 19 Dec) never counts
  if k <> 'replace' and exists (select 1 from public.access_write_jobs j where j.order_id = p_order and j.status = 'written'
              and coalesce(j.result ->> 'target', 'live') <> 'test') then
    raise exception 'This order has already been written into Access.';
  end if;
  if exists (select 1 from public.access_write_jobs j where j.order_id = p_order and j.status in ('queued', 'taken')) then
    raise exception 'This order is already waiting for the server.';
  end if;
  if k = 'split' then
    -- Part 2 of a split: its own new Access job; the parent must be in Access already
    if o.split_of is null then raise exception 'This order is not a split part.'; end if;
    if o.access_order_id is not null then raise exception 'This split part is already linked to an Access job.'; end if;
    if coalesce((p_plan->>'parentAccessOrderId')::bigint, -1) is distinct from
       (select p.access_order_id::bigint from public.dealer_orders p where p.id = o.split_of) then
      raise exception 'Write the first part into Access first (the plan names a different parent job).';
    end if;
  end if;
  -- Andrew 19 Dec (CIN Mayer): while the server writes only the TEST copy, an order
  -- already linked to a live Access job may still be tried there (as a TST copy);
  -- the plan is marked testOnly so the server refuses it if it is writing live
  if k = 'new' and o.access_order_id is not null then
    if exists (select 1 from public.access_write_server s where s.target = 'test') then
      p_plan := p_plan || jsonb_build_object('testOnly', true, 'linkedOrderNo', coalesce(o.access_order_no, o.access_order_id::text));
    else
      raise exception 'This order is already linked to an Access job.';
    end if;
  end if;
  -- Accept the Changes (Andrew 20 Dec): only for an order already in Access, and only its own job
  if k = 'replace' then
    if o.access_order_id is null then raise exception 'This order is not in Access yet: use Accept the Order.'; end if;
    if coalesce((p_plan->>'accessOrderId')::bigint, -1) <> o.access_order_id then
      raise exception 'The plan names a different Access job from the one this order is linked to.';
    end if;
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
  if p_status not in ('written', 'previewed', 'refused', 'failed') then raise exception 'Unknown status %', p_status; end if;
  update public.access_write_jobs set status = p_status, message = left(p_message, 2000), result = p_result, done_at = now()
   where id = p_job
     and (status = 'taken'
          -- a late report (the connection dropped after Access was written) still counts
          or (status = 'failed' and message like 'The server took this and never reported back.%'))
  returning * into j;
  if not found then raise exception 'Job % is not waiting for a report.', p_job; end if;
  -- a new order now has its Access job: link it, as the Link button would
  -- only a write into live Access links the order (a TEST write leaves it free to write again)
  if p_status = 'written' and j.kind in ('new', 'split') and (p_result->>'order_id') is not null
     and coalesce(p_result ->> 'target', 'live') <> 'test' then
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

-- ---------- 5. what the Quotation Utility job adds (Grinyer orders) -------
-- Andrew 19 Dec: router and stop, mixed door picks (A to D), Glissade frame and
-- insert, handles come from the job the order was made from. The signed copy
-- (portalLines, Quotation Utility 2.99.20 on) wins; older jobs fall back to
-- the opening's ticked door type. Keyed by opening number. Admins only.
create or replace function public.gidc_access_job_extras(p_order uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  root uuid;
  d jsonb;
  out_ jsonb := '{}'::jsonb;
  op jsonb; o jsonb; l jsonb; e jsonb; k text;
begin
  if not public.can_write_access() then raise exception 'Not allowed.'; end if;
  select coalesce(x.split_of, x.id) into root from public.dealer_orders x where x.id = p_order;
  select j.data into d
    from public.measurement_portal_orders m join public.jobs j on j.id = m.job_id
   where m.order_id = root limit 1;
  if d is null then return out_; end if;
  for op in select * from jsonb_array_elements(coalesce(d -> 'openings', '[]'::jsonb)) loop
    for o in select * from jsonb_array_elements(coalesce(op -> 'options', '[]'::jsonb)) loop
      continue when not coalesce((o ->> 'include')::boolean, false);
      e := jsonb_build_object(
        'routerStop',   coalesce(o -> 'v' ->> 'routerStop', ''),
        'handleType',   coalesce(o -> 'v' ->> 'handleType', ''),
        'handleStyle',  coalesce(o -> 'v' ->> 'handleStyle', ''),
        'hwColour',     coalesce(o -> 'v' ->> 'hwColour', ''),
        'frameColour',  coalesce(o -> 'v' ->> 'frameColour', ''),
        'insertColour', coalesce(o -> 'v' ->> 'insertColour', ''),
        'mix', case when coalesce((o -> 'v' ->> 'mixTypes')::boolean, false)
                     and jsonb_typeof(o -> 'v' -> 'mix') = 'array' then o -> 'v' -> 'mix' end,
        'from', 'openings');
      out_ := out_ || jsonb_build_object(op ->> 'number', jsonb_strip_nulls(e));
    end loop;
  end loop;
  -- the signed copy, where it carries the field
  for l in select * from jsonb_array_elements(coalesce(d -> 'portalLines' -> 'lines', '[]'::jsonb)) loop
    e := coalesce(out_ -> (l ->> 'opening'), '{}'::jsonb);
    foreach k in array array['routerStop', 'handleType', 'handleStyle', 'hwColour', 'frameColour', 'insertColour'] loop
      if l ? k then e := e || jsonb_build_object(k, coalesce(l ->> k, '')); end if;
    end loop;
    if l ? 'mix' then
      e := (e - 'mix') || case when jsonb_typeof(l -> 'mix') = 'array' then jsonb_build_object('mix', l -> 'mix') else '{}'::jsonb end;
    end if;
    if l ? 'routerStop' then e := e || '{"from": "signed"}'::jsonb; end if;
    out_ := out_ || jsonb_build_object(l ->> 'opening', e);
  end loop;
  return out_;
end $$;
revoke all on function public.gidc_access_job_extras(uuid) from public, anon;
grant execute on function public.gidc_access_job_extras(uuid) to authenticated;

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

-- ---------- 6. TEST only orders and the move to live (Andrew 19 Dec) -----
-- "what about making sure we're not going to miss sending real orders to
-- real access": while the server writes only the TEST copy, every order
-- accepted there is listed, and once the server is switched to live they
-- can all be written into live Access from the plan that was accepted.

-- what the server program is writing to, as it last said (one row)
create table if not exists public.access_write_server (
  id        int primary key default 1 check (id = 1),
  target    text not null check (target in ('test', 'live', 'nowrite')),
  seen_at   timestamptz not null default now()
);
alter table public.access_write_server enable row level security;
drop policy if exists access_write_server_read on public.access_write_server;
create policy access_write_server_read on public.access_write_server for select using (public.can_write_access());

create or replace function public.gidc_access_write_seen(p_target text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_target not in ('test', 'live', 'nowrite') then return; end if;
  insert into public.access_write_server (id, target, seen_at) values (1, p_target, now())
  on conflict (id) do update set target = excluded.target, seen_at = excluded.seen_at;
end $$;
revoke all on function public.gidc_access_write_seen(text) from public, anon, authenticated;
grant execute on function public.gidc_access_write_seen(text) to service_role;

-- every order written into the TEST copy and never into live Access
create or replace function public.gidc_access_write_test_only()
returns table (order_id uuid, job_id bigint, kind text, written_at timestamptz, message text)
language sql stable security definer set search_path = public as $$
  select distinct on (j.order_id) j.order_id, j.id, j.kind, j.done_at, j.message
    from public.access_write_jobs j
   where public.can_write_access()
     and j.status = 'written' and j.result ->> 'target' = 'test'
     and not exists (select 1 from public.access_write_jobs l where l.order_id = j.order_id
                      and l.status = 'written' and coalesce(l.result ->> 'target', 'live') <> 'test')
   order by j.order_id, j.id desc
$$;
revoke all on function public.gidc_access_write_test_only() from public, anon;
grant execute on function public.gidc_access_write_test_only() to authenticated;

-- one TEST only order into live Access, with the plan that was accepted.
-- Refused unless the server said in the last 15 minutes that it writes live,
-- so it can never go to the TEST copy a second time by mistake.
create or replace function public.gidc_access_write_to_live(p_order uuid)
returns bigint language plpgsql security definer set search_path = public as $$
declare
  p jsonb;
  o public.dealer_orders%rowtype;
begin
  if not public.can_write_access() then raise exception 'Only Grinyer administrators can write an order into Access.'; end if;
  if not exists (select 1 from public.access_write_server s where s.target = 'live' and s.seen_at > now() - interval '15 minutes') then
    raise exception 'The server is not writing to live Access yet. Nothing sent.';
  end if;
  select j.plan into p from public.access_write_jobs j
   where j.order_id = p_order and j.status = 'written' and j.result ->> 'target' = 'test'
   order by j.id desc limit 1;
  if p is null then raise exception 'This order has no TEST write to copy.'; end if;
  p := p - 'testOnly' - 'linkedOrderNo';
  select * into o from public.dealer_orders where id = p_order;
  -- Part 2 of a split names the first part's job as it is linked now
  if p ->> 'kind' = 'split' and o.split_of is not null then
    p := p || jsonb_build_object('parentAccessOrderId',
           (select d.access_order_id from public.dealer_orders d where d.id = o.split_of));
  end if;
  return public.gidc_access_write_queue(p_order, p);
end $$;
revoke all on function public.gidc_access_write_to_live(uuid) from public, anon;
grant execute on function public.gidc_access_write_to_live(uuid) to authenticated;
