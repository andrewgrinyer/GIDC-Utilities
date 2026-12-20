-- ====================================================================
--  PAINT SIGN OFF, ON SITE OR BY EMAIL (Final Measure 1.31, the
--  paint-signoff function, the homeowner page measurement.gidc.ca/paint,
--  the cutting server program writing the colour into Access)
--  Run this in the Supabase SQL editor AFTER final-measure.sql and
--  change-orders.sql.
--  SAFE TO RUN TWICE: tables and columns are only added if missing,
--  functions and triggers are replaced. No order, job, login or change
--  order is changed by running it.
-- ====================================================================
--
--  Andrew, 20 December 2026:
--    * When the homeowner cannot confirm the paint colour at the
--      measurement, the measure tech sends the paint sign off to sign by
--      email instead. The homeowner picks one of the four standard
--      Sherwin Williams colours (Extra White SW 7006, Pure White SW 7005,
--      Alabaster SW 7008, Pearly White SW 7009) or Benjamin Moore
--      Chantilly Lace OC-65, all in a semi gloss finish, reads that a late
--      choice adds to the lead time and can delay the install and that
--      custom colours cost extra (ask the salesperson), and signs.
--      Sanchita is copied to follow up.
--    * Signed, on site or by email, it updates the order by itself: the
--      portal order (which Final Measure and the dealer portal show) and
--      Access. Picking the colour is NOT a change order.
--    * If the homeowner later calls or emails to change the colour, the
--      same form is sent again. That one, once signed, files a change order
--      so the team knows the colour changed.
--
--  How it fits together:
--    * paint_signoffs: one row per link sent (the paint-signoff function,
--      service role only). kind 'first' = the colour is being chosen,
--      kind 'change' = the order already had a signed colour.
--    * gidc_paint_remote_apply(): the homeowner signed. Writes the sign off
--      where the sign off at the house goes (form.finalMeasure.colourSignOff,
--      where = 'remote') and the colour onto each door line (paintColour,
--      and final.paintChosen). A 'change' one files the change order.
--    * The sign off at the house (Final Measure 1.31) puts the colour on
--      the door lines through gidc_fm_save the same way, as final.paintChosen
--      plus the line's paintColour, never final.paintColour, so it files no
--      change order.
--    * access_paint_writes: every new sign off (and a declined change order,
--      which puts the colour back) queues the order's door colours for
--      Access. The cutting server program (gidc-cutting-sync.ps1) takes
--      them through the cutting-sync function and writes DoorOrders on the
--      server's own disk, the way it writes the door statuses.
--    * A phone that had the order open before the homeowner signed would
--      save its older copy over the top. The trigger keeps a sign off made
--      by email over any older one.
-- ====================================================================

do $$
begin
  if to_regprocedure('public.can_final_measure()') is null then
    raise exception 'Run final-measure.sql first.';
  end if;
  if to_regclass('public.change_orders') is null then
    raise exception 'Run change-orders.sql first.';
  end if;
end $$;

create extension if not exists pgcrypto;

-- ---------- 1. one row per link sent --------------------------------
create table if not exists public.paint_signoffs (
  id            uuid primary key default gen_random_uuid(),
  token_hash    text not null unique,               -- sha256 hex of the link secret
  order_id      uuid not null,                      -- dealer_orders.id
  kind          text not null default 'first' check (kind in ('first', 'change')),
  job_id        text,
  customer      text,
  address       text,
  rep_name      text,
  colours       jsonb not null default '[]'::jsonb, -- [{colour, doors[], locations[]}] as sent
  hardware      jsonb not null default '[]'::jsonb, -- hardware changes to sign for, as sent
  sent_to       text not null,
  cc            text[] not null default '{}',
  sent_by       uuid,
  sent_by_name  text,
  sent_by_email text,
  sent_at       timestamptz not null default now(),
  expires_at    timestamptz not null default now() + interval '60 days',
  opened_at     timestamptz,
  status        text not null default 'sent' check (status in ('sent', 'signed', 'cancelled')),
  signer_name   text,
  sig           text,                               -- PNG data URL
  picks         jsonb,                              -- [{colour, doors[], to}]
  signed_at     timestamptz,                        -- server time
  signer_ip     text,
  signer_agent  text,
  co_id         uuid,                               -- change order filed from it
  emails        jsonb not null default '[]'::jsonb
);
alter table public.paint_signoffs add column if not exists kind text not null default 'first';
create index if not exists paint_signoffs_order on public.paint_signoffs (order_id, sent_at desc);
alter table public.paint_signoffs enable row level security;
-- no policies, on purpose: only the paint-signoff function reads or writes it
revoke all on public.paint_signoffs from anon, authenticated;
comment on table public.paint_signoffs is
  'Paint sign offs sent to the homeowner by email (Andrew 20 Dec 2026). RLS on with no policies: '
  'only the paint-signoff edge function (service role) reads or writes it.';

-- ---------- 2. the colours waiting to go into Access -----------------
create table if not exists public.access_paint_writes (
  id          bigserial primary key,
  order_id    uuid not null,                        -- dealer_orders.id
  order_no    text not null,                        -- Access job number (form.fromJob.order_no)
  lines       jsonb not null,                       -- [{opening, colour}]
  why         text,
  status      text not null default 'pending' check (status in ('pending', 'done', 'error', 'replaced')),
  note        text,
  results     jsonb,
  created_at  timestamptz not null default now(),
  done_at     timestamptz
);
create index if not exists access_paint_writes_pending on public.access_paint_writes (status, id);
alter table public.access_paint_writes enable row level security;
revoke all on public.access_paint_writes from anon, authenticated;
comment on table public.access_paint_writes is
  'Door paint colours to write into Access DoorOrders (Andrew 20 Dec 2026). Taken by the cutting '
  'server program through the cutting-sync function (service role only).';

-- ---------- 3. where the link stands, on the order ------------------
create or replace function public.gidc_paint_remote_mark(p_order uuid, p_pr jsonb)
returns void language sql security definer set search_path = public as $$
  update public.dealer_orders
     set form = coalesce(form, '{}'::jsonb) || jsonb_build_object('finalMeasure',
           coalesce(form -> 'finalMeasure', '{}'::jsonb) || jsonb_build_object('paintRemote',
             coalesce(form #> '{finalMeasure,paintRemote}', '{}'::jsonb) || p_pr))
   where id = p_order
$$;
revoke all on function public.gidc_paint_remote_mark(uuid, jsonb) from public, anon, authenticated;

-- ---------- 4. the homeowner signed ---------------------------------
-- Returns {applied, co_id}.
create or replace function public.gidc_paint_remote_apply(p_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  s     public.paint_signoffs%rowtype;
  d     public.dealer_orders%rowtype;
  so    jsonb;
  f     jsonb;
  rows_ jsonb;
  ch    jsonb := '[]'::jsonb;
  nid   uuid;
  at_   text;
begin
  select * into s from public.paint_signoffs where id = p_id;
  if not found or s.status <> 'signed' then raise exception 'That paint sign off is not signed.'; end if;
  select * into d from public.dealer_orders where id = s.order_id for update;
  if not found then raise exception 'That order is no longer in the portal.'; end if;

  at_ := to_char(s.signed_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  so := jsonb_strip_nulls(jsonb_build_object(
    'name', s.signer_name, 'sig', s.sig, 'at', at_, 'by', 'Signed by email', 'where', 'remote',
    'ip', s.signer_ip, 'request', s.id, 'kind', s.kind,
    'colours', (select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                  'colour', p ->> 'colour', 'doors', coalesce(p -> 'doors', '[]'::jsonb),
                  'ok', lower(p ->> 'to') = lower(p ->> 'colour'),
                  'to', case when lower(p ->> 'to') <> lower(p ->> 'colour') then p ->> 'to' end))), '[]'::jsonb)
                  from jsonb_array_elements(coalesce(s.picks, '[]'::jsonb)) p),
    'hardware', (select coalesce(jsonb_agg(jsonb_build_object('opening', h ->> 'opening',
                  'handleType', coalesce(h ->> 'handleType', ''), 'handleStyle', coalesce(h ->> 'handleStyle', ''),
                  'hwColour', coalesce(h ->> 'hwColour', ''))), '[]'::jsonb)
                  from jsonb_array_elements(coalesce(s.hardware, '[]'::jsonb)) h)));

  -- a later change: each door whose colour moves is one line of the change order
  if s.kind = 'change' then
    select coalesce(jsonb_agg(jsonb_build_object(
             'opening', r ->> 'opening', 'location', coalesce(r ->> 'location', ''), 'kind', 'colour',
             'was', coalesce(r ->> 'paintColour', ''), 'now', pk ->> 'to',
             'set', jsonb_build_object('paintColour', pk ->> 'to')) order by n), '[]'::jsonb)
      into ch
      from (select r, n,
                   (select p from jsonb_array_elements(coalesce(s.picks, '[]'::jsonb)) p
                     where coalesce(p -> 'doors', '[]'::jsonb) ? (r ->> 'opening') limit 1) pk
              from jsonb_array_elements(coalesce(d.form -> 'rows', '[]'::jsonb)) with ordinality t(r, n)) x
     where pk is not null and lower(trim(coalesce(r ->> 'paintColour', ''))) <> lower(trim(pk ->> 'to'));
  end if;

  -- every door the homeowner signed for takes the colour on its line
  -- (paintColour) and as the colour chosen (final.paintChosen); an older
  -- final.paintColour from a change at the house comes off
  select coalesce(jsonb_agg(
           case when pk is null then r
                else r || jsonb_build_object('paintColour', pk ->> 'to',
                       'final', (coalesce(r -> 'final', '{}'::jsonb) - 'paintColour')
                                || jsonb_build_object('paintChosen', pk ->> 'to'))
           end order by n), '[]'::jsonb)
    into rows_
    from (select r, n,
                 (select p from jsonb_array_elements(coalesce(s.picks, '[]'::jsonb)) p
                   where coalesce(p -> 'doors', '[]'::jsonb) ? (r ->> 'opening') limit 1) pk
            from jsonb_array_elements(coalesce(d.form -> 'rows', '[]'::jsonb)) with ordinality t(r, n)) x;

  f := jsonb_set(coalesce(d.form, '{}'::jsonb), '{rows}', rows_)
       || jsonb_build_object('finalMeasure', coalesce(d.form -> 'finalMeasure', '{}'::jsonb)
            || jsonb_build_object('colourSignOff', so,
                 'paintRemote', coalesce(d.form #> '{finalMeasure,paintRemote}', '{}'::jsonb)
                   || jsonb_build_object('id', s.id, 'status', 'signed', 'signedAt', at_, 'name', s.signer_name)));

  if jsonb_array_length(ch) > 0 then
    insert into public.change_orders(order_id, job_id, changes, sign_off, customer, rep_name, sent_by, sent_by_name)
    values (d.id, f #>> '{fromJob,id}', ch,
            jsonb_build_object('name', s.signer_name, 'at', at_, 'by', 'Signed by email', 'sig', s.sig),
            coalesce(f #>> '{fromJob,customer}', d.order_ref), f #>> '{fromJob,rep}', s.sent_by, s.sent_by_name)
    returning id into nid;
    f := f || jsonb_build_object('changeOrder', jsonb_build_object('id', nid, 'status', 'waiting', 'at', now(), 'changes', ch));
    update public.paint_signoffs set co_id = nid where id = s.id;
  end if;

  update public.dealer_orders set form = f where id = d.id;
  return jsonb_build_object('applied', true, 'co_id', nid);
end $$;
revoke all on function public.gidc_paint_remote_apply(uuid) from public, anon, authenticated;

-- ---------- 5. guard and Access queue on every order save ------------
create or replace function public.dealer_orders_paint_signoff()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  o_so jsonb := old.form #> '{finalMeasure,colourSignOff}';
  n_so jsonb;
  o_pr jsonb := old.form #> '{finalMeasure,paintRemote}';
  n_pr jsonb := new.form #> '{finalMeasure,paintRemote}';
  keep_so boolean := false;
  keep_pr boolean := false;
  rank_ text[] := array['sent', 'cancelled', 'signed'];
  ono  text;
  lns  jsonb;
  declined boolean;
begin
  if old.form is null or new.form is null then return new; end if;
  n_so := new.form #> '{finalMeasure,colourSignOff}';

  -- (a) an older copy never replaces a sign off made by email
  if o_so ->> 'where' = 'remote'
     and (n_so is null or coalesce(n_so ->> 'at', '') < coalesce(o_so ->> 'at', '')) then
    keep_so := true;
  end if;
  if o_pr is not null and (n_pr is null
       or coalesce(n_pr ->> 'sentAt', '') < coalesce(o_pr ->> 'sentAt', '')
       or (coalesce(n_pr ->> 'sentAt', '') = coalesce(o_pr ->> 'sentAt', '')
           and coalesce(array_position(rank_, n_pr ->> 'status'), 0) < coalesce(array_position(rank_, o_pr ->> 'status'), 0))) then
    keep_pr := true;
  end if;
  if keep_so or keep_pr then
    new.form := new.form || jsonb_build_object('finalMeasure', coalesce(new.form -> 'finalMeasure', '{}'::jsonb)
                  || case when keep_so then jsonb_build_object('colourSignOff', o_so) else '{}'::jsonb end
                  || case when keep_pr then jsonb_build_object('paintRemote', o_pr) else '{}'::jsonb end);
  end if;
  if keep_so then
    -- the colours the homeowner signed for stay on the doors
    new.form := jsonb_set(new.form, '{rows}', (
      select coalesce(jsonb_agg(
               case when c is null then r
                    else r || jsonb_build_object('paintColour', coalesce(c ->> 'to', c ->> 'colour'),
                           'final', (coalesce(r -> 'final', '{}'::jsonb) - 'paintColour')
                                    || jsonb_build_object('paintChosen', coalesce(c ->> 'to', c ->> 'colour')))
               end order by n), '[]'::jsonb)
        from (select r, n,
                     (select c from jsonb_array_elements(coalesce(o_so -> 'colours', '[]'::jsonb)) c
                       where coalesce(c -> 'doors', '[]'::jsonb) ? (r ->> 'opening') limit 1) c
                from jsonb_array_elements(coalesce(new.form -> 'rows', '[]'::jsonb)) with ordinality t(r, n)) x));
  end if;
  n_so := new.form #> '{finalMeasure,colourSignOff}';

  -- (b) a new sign off, or a declined change order putting the colour
  -- back, sends the order's door colours to Access (Grinyer jobs only: they
  -- carry the Access job number)
  ono := nullif(trim(new.form #>> '{fromJob,order_no}'), '');
  declined := new.form #>> '{changeOrder,status}' = 'declined'
              and (old.form #>> '{changeOrder,status}') is distinct from 'declined';
  if ono is not null and (declined
       or (n_so is not null and coalesce(n_so ->> 'sig', '') <> ''
           and coalesce(n_so ->> 'at', '') is distinct from coalesce(o_so ->> 'at', ''))) then
    select coalesce(jsonb_agg(jsonb_build_object('opening', r ->> 'opening', 'colour', trim(r ->> 'paintColour')) order by n), '[]'::jsonb)
      into lns
      from jsonb_array_elements(coalesce(new.form -> 'rows', '[]'::jsonb)) with ordinality t(r, n)
     where coalesce(trim(r ->> 'opening'), '') <> '' and coalesce(trim(r ->> 'paintColour'), '') <> '';
    if jsonb_array_length(lns) > 0 then
      update public.access_paint_writes set status = 'replaced', done_at = now()
       where order_id = new.id and status = 'pending';
      insert into public.access_paint_writes(order_id, order_no, lines, why)
      values (new.id, ono, lns, case when declined then 'change order declined' else 'paint sign off' end);
    end if;
  end if;
  return new;
end $$;
drop trigger if exists dealer_orders_paint_signoff_trg on public.dealer_orders;
create trigger dealer_orders_paint_signoff_trg
  before update of form on public.dealer_orders
  for each row execute function public.dealer_orders_paint_signoff();

-- ---------- 6. the server program takes and reports -----------------
create or replace function public.paint_access_pending()
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'order_no', order_no, 'lines', lines, 'why', why) order by id), '[]'::jsonb)
    from (select * from public.access_paint_writes where status = 'pending' order by id limit 50) w
$$;
revoke all on function public.paint_access_pending() from public, anon, authenticated;

-- p_results: [{id, state ('done' | 'error'), note, lines: [{opening, state, note}]}]
create or replace function public.paint_access_report(p_results jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb; w public.access_paint_writes%rowtype; n int := 0;
begin
  for r in select x from jsonb_array_elements(coalesce(p_results, '[]'::jsonb)) x loop
    select * into w from public.access_paint_writes where id = (r ->> 'id')::bigint;
    if not found or w.status <> 'pending' then continue; end if;
    update public.access_paint_writes
       set status = case when r ->> 'state' = 'error' then 'error' else 'done' end,
           note = left(r ->> 'note', 500), results = r -> 'lines', done_at = now()
     where id = w.id;
    -- what Access says, on the order, for Final Measure and the portal
    update public.dealer_orders
       set form = coalesce(form, '{}'::jsonb) || jsonb_build_object('finalMeasure',
             coalesce(form -> 'finalMeasure', '{}'::jsonb) || jsonb_build_object('paintAccess',
               jsonb_build_object('state', case when r ->> 'state' = 'error' then 'error' else 'done' end,
                                  'note', left(r ->> 'note', 500), 'at', now())))
     where id = w.order_id;
    n := n + 1;
  end loop;
  return jsonb_build_object('reported', n);
end $$;
revoke all on function public.paint_access_report(jsonb) from public, anon, authenticated;

notify pgrst, 'reload schema';
