-- ====================================================================
--  CHANGE ORDERS FROM FINAL MEASURE (Final Measure 1.29, Quotation
--  Utility 2.99.21, dealer portal 2.34, Tools 3.33)
--  Run this in the Supabase SQL editor AFTER final-measure.sql.
--  SAFE TO RUN TWICE: tables and columns are only added if missing,
--  functions, triggers and the portal_users view are replaced. No order,
--  job, login or request is changed by running it.
-- ====================================================================
--
--  Andrew, 19 December 2026: a paint colour or hardware change made in
--  Final Measure should update the quote, issue a change order that copies
--  the salesperson and the change order group, and there must be a way to
--  decide if the quote and contract need adjusting. His answers the same
--  day: the group is changeorder@grinyer.ca; the salesperson is the job's
--  Sales Rep name matched to that person's login, else whoever made the
--  job; the change order group can press the review buttons; with no price
--  change the customer's signature at the house is enough; a hardware change
--  needs the customer's signature too.
--
--  How it fits together:
--    * Final Measure never writes the Quotation Utility job (decided 10
--      Dec). When the tech confirms, gidc_fm_change_order() works out from
--      the order and the SIGNED contract lines on the job which doors have a
--      new colour or new hardware, checks the customer signed for exactly
--      those, and files one change order request (change_orders). The
--      send-change-order function emails it.
--    * Nothing on the signed quote changes until somebody who may decide
--      (an administrator, or a login with the Change Order tick) presses a
--      button in the Quotation Utility. The app changes the job itself, as
--      that person, through its own Change Order 001, 002 revisions, then
--      records the decision with gidc_co_decide(), which also brings the
--      portal order into line (approved: the new hardware goes onto the
--      lines; declined: the contract colour goes back).
--    * The Change Order tick (profiles.change_order) is the change order
--      group. It sits on top of any team access, is ticked on the People
--      screen of the tools site, and only an administrator can change it.
--  Who may is decided by helpers written as lists of who MAY (allowlists).
-- ====================================================================

do $$
begin
  if to_regprocedure('public.can_final_measure()') is null then
    raise exception 'Run final-measure.sql first.';
  end if;
end $$;

-- ---------- 1. the Change Order tick ---------------------------------
alter table public.profiles add column if not exists change_order boolean not null default false;
comment on column public.profiles.change_order is
  'Change order group (Andrew 19 Dec 2026): may approve or decline change orders from Final Measure. Administrators always may.';

-- only an administrator ticks or unticks it (the SQL editor and the
-- create-dealer-user function have no auth.uid() and may)
create or replace function public.profiles_change_order_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if ((tg_op = 'INSERT' and new.change_order)
      or (tg_op = 'UPDATE' and new.change_order is distinct from old.change_order))
     and auth.uid() is not null and not public.is_admin() then
    raise exception 'Only an administrator can change the Change Order tick';
  end if;
  return new;
end $$;
drop trigger if exists profiles_change_order_guard_trg on public.profiles;
create trigger profiles_change_order_guard_trg
  before insert or update on public.profiles
  for each row execute function public.profiles_change_order_guard();

-- The People screen reads portal_users, so the tick goes into it. Rebuilt
-- the way final-measure.sql builds it, from whatever columns profiles has,
-- so the order these files run in does not matter. Any options already set
-- on the view (security_invoker, for one) are put back as they were.
do $$
declare cols text := 'p.id, p.name, p.email, p.role';
        has text[];
        opts text[];
begin
  select c.reloptions into opts from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relname = 'portal_users' and c.relkind = 'v';
  select array_agg(column_name::text) into has from information_schema.columns
   where table_schema = 'public' and table_name = 'profiles';
  if 'dealer_role' = any(has) then cols := cols || ', p.dealer_role'; end if;
  cols := cols || ', p.dealer_id';
  if 'created_at' = any(has) then cols := cols || ', p.created_at'; end if;
  if 'active' = any(has) then cols := cols || ', coalesce(p.active, true) as active'; end if;
  if 'email_verified_at' = any(has) then
    cols := cols || ', p.email_verified_at, (p.email_verified_at is not null) as email_verified';
  end if;
  if 'measure_tech' = any(has) then cols := cols || ', p.measure_tech'; end if;
  cols := cols || ', p.change_order';
  -- supplier-logins.sql (Tools 3.82) adds this; kept if it is there
  if 'supplier_name' = any(has) then cols := cols || ', p.supplier_name'; end if;
  -- installer.sql (Tools 3.124) adds this; kept if it is there
  if 'install_manager' = any(has) then cols := cols || ', p.install_manager'; end if;
  cols := cols || ', d.name as dealer_name';
  execute 'drop view if exists public.portal_users';
  execute format('create view public.portal_users %s as select %s from public.profiles p '
              || 'left join public.dealers d on d.id = p.dealer_id',
                 case when opts is null then '' else 'with (' || array_to_string(opts, ', ') || ')' end, cols);
  execute 'grant select on public.portal_users to authenticated';
end $$;

-- ---------- 2. who may ----------------------------------------------
-- may approve or decline: administrators and the Change Order tick
create or replace function public.can_decide_change_orders()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid() and (p.role = 'admin' or p.change_order))
$$;
revoke all on function public.can_decide_change_orders() from public, anon;
grant execute on function public.can_decide_change_orders() to authenticated;

-- may see the requests on a job in the Quotation Utility: the team roles
-- that use it (administrator, staff, sales) and the Change Order tick
create or replace function public.can_see_change_orders()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid() and (p.role in ('admin', 'user', 'sales') or p.change_order))
$$;
revoke all on function public.can_see_change_orders() from public, anon;
grant execute on function public.can_see_change_orders() to authenticated;

-- ---------- 3. the settings and the requests ------------------------
create table if not exists public.change_order_settings(
  id          integer primary key default 1 check (id = 1),
  group_email text not null default 'changeorder@grinyer.ca',
  updated_at  timestamptz not null default now());
insert into public.change_order_settings(id) values (1) on conflict (id) do nothing;
alter table public.change_order_settings enable row level security;
revoke all on public.change_order_settings from anon, authenticated;

create table if not exists public.change_orders(
  id            uuid primary key default gen_random_uuid(),
  order_id      uuid not null,
  job_id        text,
  status        text not null default 'waiting',
  changes       jsonb not null default '[]'::jsonb,   -- [{opening, location, kind, was, now, set}]
  sign_off      jsonb,                                -- {name, at, sig (PNG data URL), by}
  customer      text,
  rep_name      text,                                 -- the job's Sales Rep (Sold By)
  sent_by       uuid,
  sent_by_name  text,
  created_at    timestamptz not null default now(),
  decided_by    uuid,
  decided_by_name text,
  decided_at    timestamptz,
  reason        text,
  price_was     numeric,
  price_now     numeric,
  contract_rev  integer,
  emails        jsonb not null default '[]'::jsonb);  -- [{kind, at, to, cc}] what went out
alter table public.change_orders drop constraint if exists change_orders_status_ok;
alter table public.change_orders add constraint change_orders_status_ok
  check (status in ('waiting', 'approved', 'sent_to_sign', 'declined', 'replaced'));
create index if not exists change_orders_order_idx on public.change_orders(order_id, created_at desc);
create index if not exists change_orders_job_idx on public.change_orders(job_id, created_at desc);
-- read and written only through the functions below (and the
-- send-change-order function, with the service role)
alter table public.change_orders enable row level security;
revoke all on public.change_orders from anon, authenticated;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant select, insert, update on public.change_orders, public.change_order_settings to service_role;
  end if;
end $$;

-- ---------- 4. what changed, worked out by the database -------------
-- f is the order's form, jd the job's data. A colour or handle on the
-- order that differs from the SIGNED contract line with the same door
-- number (jobs.data -> portalLines; the line's sold record if the job has
-- none) is a change. Door numbers never change, so they match the lines.
create or replace function public.gidc_co_changes(f jsonb, jd jsonb)
returns jsonb language plpgsql stable set search_path = public as $$
declare
  r jsonb; l jsonb; fin jsonb; nh jsonb; so jsonb;
  was text; now_ text; cu jsonb;
  w_t text; w_s text; w_c text; n_t text; n_s text; n_c text;
  out jsonb := '[]'::jsonb;
begin
  so := f #> '{finalMeasure,colourSignOff}';
  cu := coalesce(so -> 'custom', f -> 'custom', '{}'::jsonb);
  for r in select x from jsonb_array_elements(coalesce(f -> 'rows', '[]'::jsonb)) with ordinality t(x, n) order by n loop
    fin := coalesce(r -> 'final', '{}'::jsonb);
    select x into l from jsonb_array_elements(coalesce(jd #> '{portalLines,lines}', '[]'::jsonb)) x
     where x ->> 'opening' = r ->> 'opening' limit 1;
    -- the colour
    now_ := nullif(trim(fin ->> 'paintColour'), '');
    if now_ is not null then
      was := coalesce(l ->> 'paintColour',
                      (select c ->> 'colour' from jsonb_array_elements(coalesce(so -> 'colours', '[]'::jsonb)) c
                        where coalesce(c -> 'doors', '[]'::jsonb) ? (r ->> 'opening') limit 1),
                      '');
      if lower(now_) = 'custom' then
        now_ := trim('Custom: ' || concat_ws(' ', nullif(trim(cu ->> 'code'), ''), nullif(trim(cu ->> 'name'), '')));
      end if;
      if lower(trim(now_)) is distinct from lower(trim(was)) then
        out := out || jsonb_build_array(jsonb_build_object(
          'opening', r ->> 'opening', 'location', coalesce(r ->> 'location', ''), 'kind', 'colour',
          'was', was, 'now', now_, 'set', jsonb_build_object('paintColour', now_)));
      end if;
    end if;
    -- the hardware
    if fin ->> 'handle' = 'changed' and jsonb_typeof(fin -> 'newHandle') = 'object' then
      nh := fin -> 'newHandle';
      w_t := coalesce(l ->> 'handleType',  r #>> '{sold,handleType}',  r ->> 'handleType',  '');
      w_s := coalesce(l ->> 'handleStyle', r #>> '{sold,handleStyle}', r ->> 'handleStyle', '');
      w_c := coalesce(l ->> 'hwColour',    r #>> '{sold,hwColour}',    r ->> 'hwColour',    '');
      n_t := coalesce(nullif(trim(nh ->> 'handleType'), ''), w_t);
      n_s := coalesce(nullif(trim(nh ->> 'handleStyle'), ''), w_s);
      n_c := coalesce(nullif(trim(nh ->> 'hwColour'), ''), w_c);
      if (n_t, n_s, n_c) is distinct from (w_t, w_s, w_c) then
        out := out || jsonb_build_array(jsonb_build_object(
          'opening', r ->> 'opening', 'location', coalesce(r ->> 'location', ''), 'kind', 'hardware',
          'was', concat_ws(', ', nullif(w_t, ''), nullif(w_s, ''), nullif(w_c, '')),
          'now', concat_ws(', ', nullif(n_t, ''), nullif(n_s, ''), nullif(n_c, '')),
          'set', jsonb_build_object('handleType', n_t, 'handleStyle', n_s, 'hwColour', n_c)));
      end if;
    end if;
  end loop;
  return out;
end $$;

-- the changes the customer did NOT sign for at the house, in words
create or replace function public.gidc_co_unsigned(f jsonb, ch jsonb)
returns text[] language plpgsql stable set search_path = public as $$
declare
  so jsonb := f #> '{finalMeasure,colourSignOff}';
  c jsonb; r jsonb; nh jsonb; miss text[] := '{}';
begin
  for c in select x from jsonb_array_elements(coalesce(ch, '[]'::jsonb)) x loop
    if so is null or coalesce(so ->> 'sig', '') = '' then
      miss := miss || ('Door ' || (c ->> 'opening') || ' ' || (c ->> 'kind')); continue;
    end if;
    select x into r from jsonb_array_elements(coalesce(f -> 'rows', '[]'::jsonb)) x where x ->> 'opening' = c ->> 'opening' limit 1;
    if c ->> 'kind' = 'colour' then
      if not exists (select 1 from jsonb_array_elements(coalesce(so -> 'colours', '[]'::jsonb)) s
                      where coalesce(s -> 'doors', '[]'::jsonb) ? (c ->> 'opening')
                        and (lower(s ->> 'to') = lower(r #>> '{final,paintColour}')
                             or (lower(r #>> '{final,paintColour}') = 'custom' and s ->> 'to' like 'Custom%'))) then
        miss := miss || ('Door ' || (c ->> 'opening') || ' colour');
      end if;
    else
      nh := coalesce(r #> '{final,newHandle}', '{}'::jsonb);
      if not exists (select 1 from jsonb_array_elements(coalesce(so -> 'hardware', '[]'::jsonb)) s
                      where s ->> 'opening' = c ->> 'opening'
                        and coalesce(s ->> 'handleType', '')  = coalesce(nh ->> 'handleType', '')
                        and coalesce(s ->> 'handleStyle', '') = coalesce(nh ->> 'handleStyle', '')
                        and coalesce(s ->> 'hwColour', '')    = coalesce(nh ->> 'hwColour', '')) then
        miss := miss || ('Door ' || (c ->> 'opening') || ' hardware');
      end if;
    end if;
  end loop;
  return miss;
end $$;

-- the request as the apps see it (the signature only where asked for)
create or replace function public.gidc_co_json(c public.change_orders, with_sig boolean)
returns jsonb language sql stable as $$
  select jsonb_build_object(
    'id', c.id, 'order_id', c.order_id, 'job_id', c.job_id, 'status', c.status, 'changes', c.changes,
    'sign_off', case when with_sig then c.sign_off else c.sign_off - 'sig' end,
    'customer', c.customer, 'rep_name', c.rep_name, 'sent_by_name', c.sent_by_name, 'created_at', c.created_at,
    'decided_by_name', c.decided_by_name, 'decided_at', c.decided_at, 'reason', c.reason,
    'price_was', c.price_was, 'price_now', c.price_now, 'contract_rev', c.contract_rev,
    'emailed', jsonb_array_length(c.emails) > 0)
$$;

-- ---------- 5. Final Measure files the request ----------------------
-- Called after the tech confirms. Returns {none} when nothing changed,
-- {id, same} when the same request is already filed, {id, created}.
create or replace function public.gidc_fm_change_order(p_order uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  d   public.dealer_orders%rowtype;
  jd  jsonb;
  ch  jsonb;
  miss text[];
  cur public.change_orders%rowtype;
  nid uuid;
  me  text;
  has_cur boolean;
begin
  if not public.can_final_measure() then
    raise exception 'This app is for administrators and measurement techs.';
  end if;
  select d0.* into d from public.dealer_orders d0
    join public.measurement_portal_orders m on m.order_id = d0.id
   where d0.id = p_order for update of d0;
  if not found then raise exception 'That order is no longer in the portal.'; end if;
  select j.data into jd from public.jobs j where j.id = d.form #>> '{fromJob,id}';
  ch := public.gidc_co_changes(d.form, coalesce(jd, '{}'::jsonb));

  select * into cur from public.change_orders
   where order_id = p_order and status in ('waiting', 'approved', 'sent_to_sign', 'declined')
   order by created_at desc limit 1;
  has_cur := found;

  if jsonb_array_length(ch) = 0 then
    -- changed back to the contract: a request nobody has decided is withdrawn
    if has_cur and cur.status = 'waiting' then
      update public.change_orders set status = 'replaced' where id = cur.id;
      update public.dealer_orders set form = form - 'changeOrder' where id = p_order;
    end if;
    return jsonb_build_object('none', true);
  end if;

  miss := public.gidc_co_unsigned(d.form, ch);
  if array_length(miss, 1) > 0 then
    raise exception 'The customer has not signed for these changes yet: %. Open Door Colours, Hardware and Sign Off.',
      array_to_string(miss, ', ');
  end if;

  if has_cur and cur.changes = ch then
    return jsonb_build_object('id', cur.id, 'same', true, 'status', cur.status, 'emailed', jsonb_array_length(cur.emails) > 0);
  end if;
  if has_cur and cur.status = 'waiting' then
    update public.change_orders set status = 'replaced' where id = cur.id;
  end if;

  select p.name into me from public.profiles p where p.id = auth.uid();
  insert into public.change_orders(order_id, job_id, changes, sign_off, customer, rep_name, sent_by, sent_by_name)
  values (p_order, d.form #>> '{fromJob,id}', ch,
          jsonb_build_object('name', d.form #>> '{finalMeasure,colourSignOff,name}',
                             'at',   d.form #>> '{finalMeasure,colourSignOff,at}',
                             'by',   d.form #>> '{finalMeasure,colourSignOff,by}',
                             'sig',  d.form #>> '{finalMeasure,colourSignOff,sig}'),
          coalesce(d.form #>> '{fromJob,customer}', d.order_ref),
          d.form #>> '{fromJob,rep}', auth.uid(), me)
  returning id into nid;
  update public.dealer_orders
     set form = coalesce(form, '{}'::jsonb) || jsonb_build_object('changeOrder',
           jsonb_build_object('id', nid, 'status', 'waiting', 'at', now(), 'changes', ch))
   where id = p_order;
  return jsonb_build_object('id', nid, 'created', true, 'status', 'waiting');
end $$;
revoke all on function public.gidc_fm_change_order(uuid) from public, anon;
grant execute on function public.gidc_fm_change_order(uuid) to authenticated;

-- the newest request on an order, for the Final Measure job screen
create or replace function public.gidc_fm_co_status(p_order uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare c public.change_orders%rowtype;
begin
  if not public.can_final_measure() then
    raise exception 'This app is for administrators and measurement techs.';
  end if;
  select * into c from public.change_orders where order_id = p_order and status <> 'replaced'
   order by created_at desc limit 1;
  if not found then return null; end if;
  return public.gidc_co_json(c, false);
end $$;
revoke all on function public.gidc_fm_co_status(uuid) from public, anon;
grant execute on function public.gidc_fm_co_status(uuid) to authenticated;

-- ---------- 6. the Quotation Utility reads and decides --------------
-- The requests on one job (p_job), or the one request a link names (p_id).
create or replace function public.gidc_co_list(p_job text default null, p_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.can_see_change_orders() then
    raise exception 'Change orders are for the office and sales team.';
  end if;
  return jsonb_build_object(
    'may_decide', public.can_decide_change_orders(),
    'items', coalesce((select jsonb_agg(public.gidc_co_json(c, true) order by c.created_at desc)
                         from public.change_orders c
                        where c.status <> 'replaced'
                          and ((p_id is not null and c.id = p_id) or (p_id is null and c.job_id = p_job))), '[]'::jsonb));
end $$;
revoke all on function public.gidc_co_list(text, uuid) from public, anon;
grant execute on function public.gidc_co_list(text, uuid) to authenticated;

-- The decision. The app has already changed the job (as the person
-- deciding) for an approval; this records it and brings the portal order
-- into line. p_decision: approved, sent_to_sign or declined (needs a reason).
create or replace function public.gidc_co_decide(p_id uuid, p_decision text, p_reason text,
                                                 p_price_was numeric, p_price_now numeric, p_rev integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  c  public.change_orders%rowtype;
  d  public.dealer_orders%rowtype;
  rows_ jsonb;
  me text;
begin
  if not public.can_decide_change_orders() then
    raise exception 'Only an administrator or the change order group can decide a change order.';
  end if;
  if p_decision not in ('approved', 'sent_to_sign', 'declined') then
    raise exception 'Unknown decision %', p_decision;
  end if;
  if p_decision = 'declined' and coalesce(trim(p_reason), '') = '' then
    raise exception 'Type the reason it is declined. It goes to the measure tech and the salesperson.';
  end if;
  select * into c from public.change_orders where id = p_id for update;
  if not found then raise exception 'That change order is not there any more.'; end if;
  if c.status <> 'waiting' then
    raise exception 'This change order was already decided (%), by % on %.', c.status,
      coalesce(c.decided_by_name, 'somebody'), coalesce(to_char(c.decided_at at time zone 'America/Toronto', 'Mon DD HH12:MI AM'), '?');
  end if;
  select p.name into me from public.profiles p where p.id = auth.uid();
  update public.change_orders
     set status = p_decision, decided_by = auth.uid(), decided_by_name = me, decided_at = now(),
         reason = nullif(trim(coalesce(p_reason, '')), ''),
         price_was = p_price_was, price_now = p_price_now, contract_rev = p_rev
   where id = p_id returning * into c;

  -- the portal order, unless it has shipped: approved, the new hardware goes
  -- onto its lines (the colour is there since the tech confirmed); declined,
  -- the contract colour goes back where the order still has the new one
  select * into d from public.dealer_orders where id = c.order_id for update;
  if found and d.status::text <> 'shipped' then
    select coalesce(jsonb_agg(
             case
               when p_decision in ('approved', 'sent_to_sign') then
                 r || coalesce((select jsonb_object_agg(e.key, e.value)
                                  from jsonb_array_elements(c.changes) ch, jsonb_each(ch -> 'set') e
                                 where ch ->> 'opening' = r ->> 'opening' and ch ->> 'kind' = 'hardware'
                                   and e.key in ('handleType', 'handleStyle', 'hwColour')), '{}'::jsonb)
               else
                 r || coalesce((select jsonb_build_object('paintColour', ch ->> 'was')
                                  from jsonb_array_elements(c.changes) ch
                                 where ch ->> 'opening' = r ->> 'opening' and ch ->> 'kind' = 'colour'
                                   and (lower(r ->> 'paintColour') = lower(ch ->> 'now')
                                        or (lower(r ->> 'paintColour') = 'custom' and ch ->> 'now' like 'Custom%'))
                                 limit 1), '{}'::jsonb)
             end order by n), '[]'::jsonb)
      into rows_
      from jsonb_array_elements(coalesce(d.form -> 'rows', '[]'::jsonb)) with ordinality t(r, n);
    update public.dealer_orders
       set form = jsonb_set(coalesce(form, '{}'::jsonb), '{rows}', rows_)
                  || jsonb_build_object('changeOrder', jsonb_build_object('id', c.id, 'status', c.status,
                       'at', c.decided_at, 'by', me, 'reason', c.reason, 'changes', c.changes))
     where id = d.id;
  end if;
  return public.gidc_co_json(c, false);
end $$;
revoke all on function public.gidc_co_decide(uuid, text, text, numeric, numeric, integer) from public, anon;
grant execute on function public.gidc_co_decide(uuid, text, text, numeric, numeric, integer) to authenticated;

notify pgrst, 'reload schema';
select 'change orders are in: Final Measure files them, the Quotation Utility decides them' as done;
