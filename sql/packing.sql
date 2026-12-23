-- =====================================================================
--  GIDC · Packing screen (Tools 3.30, 18 Dec 2026)
--
--  SAFE TO RUN TWICE. Every table, function and policy is created with
--  "if not exists" or "create or replace", or dropped first. The one change
--  to an existing table adds two columns with "if not exists".
--
--  Andrew, 18 Dec 2026: a Production screen to pack the dealer pallets.
--  Every door is scanned twice:
--    1  On     the packing list shows the next door; its sticker is scanned
--              as it goes on the pallet and it is ticked off.
--    2  Check  once every door is on, each one is scanned again to make
--              sure they all made it.
--  Andrew OK'd (18 Dec): a door scanned out of order is ticked but flagged;
--  a bifold pair is one row and needs both panel stickers; a door from
--  another pallet is refused; a fully checked pallet gets a Packed time on
--  the dealer portal pallet (pallets.packed_at). Access is not written.
--
--  The pallets and their orders are the dealer portal's (pallets,
--  pallet_orders, dealer_orders). The stickers are the Access
--  DoorOrderPanelID, the same sticker Cutting and Finishing scan, found
--  through cut_orders (sql/cutting.sql) by dealer_orders.access_order_id.
--  Tools 3.34 (Andrew 19 Dec): each sticker also carries its door's stage,
--  from finish_stage() in sql/finishing.sql (run that file first; it is
--  live), so the screen shows where every door is (Cut, Sanded, Painted...).
--  The packing order itself is worked out on the page, with the portal's
--  own packing list rules (tools-site/packing-screen/packseq.js).
--
--  WHAT IS HERE
--    can_use_packing()  who may: admin, user, manufacturing (an allowlist,
--                       the same people as Cutting and Finishing).
--    pallets.packed_at, pallets.packed_by   when the check scan finished.
--    pack_marks         every tick: pass on or check, one row per sticker
--                       (or per packing list row ticked by hand).
--    pack_state         one row: revision, so the screens reload on change.
--    pack_pallets()     the open pallets with their orders, stickers and ticks.
--    pack_mark()        a scan or a tap.
--    pack_undo()        take back a tick.
--    pack_done()        stamp the pallet Packed once every row is checked.
--
--  CLEARED FOR PACKING (Tools 3.39 + dealer portal 2.36, Andrew 20 Dec 2026)
--    "Prevent partial pallets from getting packed." The shop sees every
--    open pallet and its doors, but no door can be scanned or ticked On or
--    Check until an admin presses Clear for Packing on that pallet in the
--    dealer portal. Both screens show the status.
--    can_clear_pallet() who may clear: admin only (an allowlist).
--    pallets.cleared_at, pallets.cleared_by   when and who.
--    pallet_clear()     clear a pallet, or take the clearance off.
--    pallet_orders trigger: an order added, taken off or moved on a pallet
--                       that is not packed takes its clearance off, so a
--                       changed pallet is never packed against an old list.
--    The first time this runs, pallets the shop had already started (any
--    tick) or packed are marked cleared so work in hand is not stopped.
--
--  PALLET WEIGHT (Tools 3.40 + dealer portal 2.37, Andrew 20 Dec 2026)
--    Once every door is on and checked, the Packing screen asks the shop for
--    the pallet's weight (whole pallet, in lbs, as the customs papers' Shipment
--    lbs). pack_weight() keeps it on the dealer portal pallet
--    (pallets.weight_lbs, weight_by, weight_at) and the portal's Invoice
--    pallet screen starts its Shipment lbs from it.
--
--  ADMIN OVERRIDE FOR A STICKER THAT WILL NOT SCAN (Tools 3.116, Andrew 23 Dec 2026)
--    Andrew said no to a button the shop could use, and asked instead for
--    "an override that an admin can use from their app only". An admin,
--    signed in as themselves, can tick a door On or Check by hand when its
--    sticker will not scan. The shop's logins (manufacturing, user) never see
--    it and the database refuses it for anyone who is not an admin.
--    can_override_pack() who may: admin only (an allowlist).
--    pack_override()     the admin's tick; same rules as a scan (cleared,
--                        not packed, Check needs On), kept as how = override
--                        with the admin's name and login.
--    pack_mark() now refuses a hand tick that names a sticker, so nobody but
--    an admin can tick a stickered door without scanning it.
-- =====================================================================

-- ---------- 1. who may ------------------------------------------------
do $$
declare act text := '';
begin
  if exists (select 1 from information_schema.columns
              where table_schema = 'public' and table_name = 'profiles'
                and column_name = 'active')
  then act := 'and coalesce(p.active, true)';
  end if;
  if exists (select 1 from pg_proc f join pg_namespace n on n.oid = f.pronamespace
              where n.nspname = 'public' and f.proname = 'email_ok')
  then act := act || ' and public.email_ok()';
  end if;

  execute format($f$
    create or replace function public.can_use_packing()
    returns boolean language sql stable security definer set search_path = public as $b$
      select exists (select 1 from public.profiles p
                      where p.id = auth.uid() %s
                        and p.role in ('admin','user','manufacturing'));
    $b$ $f$, act);
end $$;
comment on function public.can_use_packing is
  'Who may use the Packing screen: admin, user (office) and manufacturing. '
  'An allowlist, so dealers, installers and any role added later are shut out.';
revoke all on function public.can_use_packing() from public, anon;
grant execute on function public.can_use_packing() to authenticated;

-- Who may clear a pallet for packing: admins only.
create or replace function public.can_clear_pallet()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.is_admin(), false);
$$;
comment on function public.can_clear_pallet is
  'Who may clear a dealer portal pallet for packing (Andrew 20 Dec 2026): admin only. An allowlist.';
revoke all on function public.can_clear_pallet() from public, anon;
grant execute on function public.can_clear_pallet() to authenticated;

-- Tools 3.116: who may tick a door whose sticker will not scan: admins only.
create or replace function public.can_override_pack()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.is_admin(), false);
$$;
comment on function public.can_override_pack is
  'Who may tick a door On or Check on the Packing screen when its sticker will not scan '
  '(Andrew 23 Dec 2026): admin only, signed in as themselves. An allowlist.';
revoke all on function public.can_override_pack() from public, anon;
grant execute on function public.can_override_pack() to authenticated;

-- ---------- 2. tables -------------------------------------------------
alter table public.pallets add column if not exists packed_at timestamptz;
alter table public.pallets add column if not exists packed_by text;
-- Tools 3.39: cleared for packing. Only on the run that adds the column,
-- a pallet already packed or with any tick on it counts as cleared, so the
-- shop keeps going on work in hand. Later runs never touch clearances.
do $$
begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public'
                    and table_name = 'pallets' and column_name = 'cleared_at') then
    alter table public.pallets add column cleared_at timestamptz;
    alter table public.pallets add column if not exists cleared_by text;
    if to_regclass('public.pack_marks') is not null then
      execute $u$update public.pallets p set cleared_at = now(), cleared_by = 'Already packing when clearance began'
                  where p.packed_at is not null
                     or exists (select 1 from public.pack_marks m where m.pallet_id = p.id and m.state = 'ok')$u$;
    else
      update public.pallets set cleared_at = now(), cleared_by = 'Already packing when clearance began'
       where packed_at is not null;
    end if;
  end if;
end $$;
alter table public.pallets add column if not exists cleared_by text;
-- Tools 3.40: the weight the shop puts in once the pallet is packed
alter table public.pallets add column if not exists weight_lbs numeric;
alter table public.pallets add column if not exists weight_by text;
alter table public.pallets add column if not exists weight_at timestamptz;

create table if not exists public.pack_marks (
  id              bigserial primary key,
  pallet_id       uuid not null,
  pass            text not null,                  -- on (loading) or check (second scan)
  row_key         text not null,                  -- <order id>:<line>:<letters>, the packing list row
  order_id        uuid,
  panel_id        integer,                        -- the Access DoorOrderPanelID; empty on a row ticked by hand
  code            text,
  how             text not null default 'scan',   -- scan or hand
  out_of_order    boolean not null default false,
  by_id           uuid default auth.uid(),
  by_name         text,
  made_at         timestamptz not null default now(),
  state           text not null default 'ok',     -- ok or undone
  undone_at       timestamptz
);
alter table public.pack_marks drop constraint if exists pack_marks_pass_ok;
alter table public.pack_marks add constraint pack_marks_pass_ok check (pass in ('on','check'));
alter table public.pack_marks drop constraint if exists pack_marks_how_ok;
alter table public.pack_marks add constraint pack_marks_how_ok check (how in ('scan','hand','override'));
alter table public.pack_marks drop constraint if exists pack_marks_state_ok;
alter table public.pack_marks add constraint pack_marks_state_ok check (state in ('ok','undone'));
create index if not exists pack_marks_pallet on public.pack_marks (pallet_id);
-- one live tick per sticker (or per hand ticked row) on each pass
drop index if exists pack_marks_one;
create unique index pack_marks_one on public.pack_marks
  (pallet_id, pass, row_key, coalesce(panel_id, 0)) where state = 'ok';

create table if not exists public.pack_state (
  id          integer primary key default 1,
  revision    bigint not null default 0,
  changed_at  timestamptz
);
alter table public.pack_state drop constraint if exists pack_state_one;
alter table public.pack_state add constraint pack_state_one check (id = 1);
insert into public.pack_state (id) values (1) on conflict (id) do nothing;

alter table public.pack_marks enable row level security;
alter table public.pack_state enable row level security;
drop policy if exists pack_marks_read on public.pack_marks;
drop policy if exists pack_state_read on public.pack_state;
create policy pack_marks_read on public.pack_marks for select to authenticated using (public.can_use_packing());
create policy pack_state_read on public.pack_state for select to authenticated using (public.can_use_packing());
revoke insert, update, delete on public.pack_marks, public.pack_state from anon, authenticated;
grant select on public.pack_marks, public.pack_state to authenticated;

-- ---------- 3. the open pallets -----------------------------------------
-- A pallet is open until it is closed or every order on it has shipped,
-- the same rule the portal's pallet screen uses (palletShipped). Each order
-- brings only the parts of its form the packing list reads, and the Access
-- lines and stickers cut_orders holds for it.
create or replace function public.pack_pallets()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare out jsonb;
begin
  if not public.can_use_packing() then raise exception 'Not allowed'; end if;
  with open_p as (
    select p.* from pallets p
     where p.closed_at is null
       and exists (select 1 from pallet_orders po where po.pallet_id = p.id)
       and exists (select 1 from pallet_orders po join dealer_orders d on d.id = po.order_id
                    where po.pallet_id = p.id and d.status::text <> 'shipped')
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', p.id, 'name', p.name, 'built_on', p.built_on,
           'packed_at', p.packed_at, 'packed_by', p.packed_by,
           'cleared_at', p.cleared_at, 'cleared_by', p.cleared_by,
           'weight_lbs', p.weight_lbs, 'weight_by', p.weight_by, 'weight_at', p.weight_at,
           'dealer', (select x.name from dealers x where x.id = p.dealer_id),
           'orders', (select coalesce(jsonb_agg(jsonb_build_object(
                         'id', d.id, 'order_ref', d.order_ref, 'customer_name', d.customer_name,
                         'status', d.status::text, 'access_order_id', d.access_order_id,
                         'form', jsonb_build_object('rows', coalesce(d.form->'rows', '[]'::jsonb),
                                                    'custom', d.form->'custom'),
                         'access', (select jsonb_build_object('order_no', c.order_no, 'lines',
                                      (select coalesce(jsonb_agg(jsonb_build_object(
                                                'id', l->'id', 'opening', l->'opening', 'type_id', l->'type_id',
                                                'status', l->'status',
                                                -- Tools 3.34 (Andrew 19 Dec): each door's stage, the
                                                -- same one the Finishing screen shows (finish_stage,
                                                -- sql/finishing.sql: Access plus the shop's own marks)
                                                'panels', (select coalesce(jsonb_agg(pp || jsonb_build_object(
                                                             'stage', public.finish_stage((pp->>'id')::int))), '[]'::jsonb)
                                                             from jsonb_array_elements(coalesce(l->'panels', '[]'::jsonb)) pp))), '[]'::jsonb)
                                         from jsonb_array_elements(c.lines) l))
                                      from cut_orders c where c.access_order_id = d.access_order_id)
                       ) order by po.position nulls last, d.id), '[]'::jsonb)
                        from pallet_orders po join dealer_orders d on d.id = po.order_id
                       where po.pallet_id = p.id),
           'marks', (select coalesce(jsonb_agg(jsonb_build_object(
                         'id', m.id, 'pass', m.pass, 'row_key', m.row_key, 'panel_id', m.panel_id,
                         'how', m.how, 'out_of_order', m.out_of_order, 'by_name', m.by_name,
                         'made_at', m.made_at) order by m.made_at, m.id), '[]'::jsonb)
                       from pack_marks m where m.pallet_id = p.id and m.state = 'ok')
         ) order by p.built_on, p.name), '[]'::jsonb)
    into out
    from open_p p;
  return jsonb_build_object('pallets', out,
    'revision', (select revision from pack_state where id = 1),
    'cut_seen', (select last_seen from cut_state where id = 1));
end $$;
revoke all on function public.pack_pallets() from public, anon;
grant execute on function public.pack_pallets() to authenticated;

-- ---------- 4. a scan or a tap ------------------------------------------
-- The page has matched the sticker to a packing list row; this keeps the
-- tick. A second tick of the same sticker on the same pass is refused as
-- already done. A check tick needs the door to be on first.
-- Tools 3.116: the rules live in pack_mark_do, which nobody can call
-- straight; pack_mark (a scan, or a hand tick of a door with no sticker) and
-- pack_override (an admin's tick of a sticker that will not scan) call it.
create or replace function public.pack_mark_do(
  p_pallet uuid, p_pass text, p_row text, p_order uuid,
  p_panel integer, p_code text, p_out_of_order boolean, p_how text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare who text; pal pallets; new_id bigint;
begin
  if not public.can_use_packing() then raise exception 'Not allowed'; end if;
  if p_how not in ('scan','hand','override') then raise exception 'Unknown tick'; end if;
  if p_how = 'override' and not public.can_override_pack() then raise exception 'Not allowed'; end if;
  if p_pass not in ('on','check') then return jsonb_build_object('ok', false, 'message', 'Unknown pass'); end if;
  select * into pal from pallets where id = p_pallet;
  if not found then return jsonb_build_object('ok', false, 'message', 'That pallet is gone'); end if;
  if pal.packed_at is not null then
    return jsonb_build_object('ok', false, 'message', 'Pallet ' || coalesce(pal.name, '') || ' is already packed. Undo its last check to open it again');
  end if;
  -- Tools 3.39 (Andrew 20 Dec): nothing goes on until an admin clears it
  if pal.cleared_at is null then
    return jsonb_build_object('ok', false, 'waiting', true, 'message', 'Pallet ' || coalesce(pal.name, '') ||
      ' is Waiting for Clearance. An admin must press Clear for Packing on it in the dealer portal first');
  end if;
  if p_order is not null and not exists (select 1 from pallet_orders where pallet_id = p_pallet and order_id = p_order) then
    return jsonb_build_object('ok', false, 'message', 'That order is no longer on pallet ' || coalesce(pal.name, ''));
  end if;
  if exists (select 1 from pack_marks where pallet_id = p_pallet and pass = p_pass and row_key = p_row
                and coalesce(panel_id, 0) = coalesce(p_panel, 0) and state = 'ok') then
    return jsonb_build_object('ok', false, 'already', true,
      'message', case p_pass when 'on' then 'Already on the pallet' else 'Already checked' end);
  end if;
  if p_pass = 'check' and not exists (select 1 from pack_marks where pallet_id = p_pallet and pass = 'on'
                                         and row_key = p_row and state = 'ok') then
    return jsonb_build_object('ok', false, 'message', 'That door was never put on. Load it first');
  end if;
  select name into who from profiles where id = auth.uid();
  insert into pack_marks (pallet_id, pass, row_key, order_id, panel_id, code, how, out_of_order, by_name)
    values (p_pallet, p_pass, p_row, p_order, p_panel, left(p_code, 40),
            p_how, coalesce(p_out_of_order, false), who)
    returning id into new_id;
  update pack_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', true, 'id', new_id);
end $$;
revoke all on function public.pack_mark_do(uuid, text, text, uuid, integer, text, boolean, text) from public, anon, authenticated;

create or replace function public.pack_mark(
  p_pallet uuid, p_pass text, p_row text, p_order uuid default null,
  p_panel integer default null, p_code text default null, p_out_of_order boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.can_use_packing() then raise exception 'Not allowed'; end if;
  -- Andrew 18 Dec: the scan proves the door is there. A hand tick that names
  -- a sticker is a stickered door ticked without its scan: admins only, by
  -- pack_override (Tools 3.116, Andrew 23 Dec).
  if nullif(trim(coalesce(p_code, '')), '') is null and p_panel is not null then
    return jsonb_build_object('ok', false, 'message', 'Scan the sticker. Only an admin can tick a door with a sticker by hand');
  end if;
  return public.pack_mark_do(p_pallet, p_pass, p_row, p_order, p_panel, nullif(trim(coalesce(p_code, '')), ''),
           p_out_of_order, case when nullif(trim(coalesce(p_code, '')), '') is null then 'hand' else 'scan' end);
end $$;
revoke all on function public.pack_mark(uuid, text, text, uuid, integer, text, boolean) from public, anon;
grant execute on function public.pack_mark(uuid, text, text, uuid, integer, text, boolean) to authenticated;

-- ---------- 4b. admin override: a sticker that will not scan (Tools 3.116) ----------
-- Andrew 23 Dec 2026: only an admin, from their own login. One call per
-- sticker (p_panel; empty for a bifold track sticker or a door with none).
-- Kept as how = override with the admin's name (by_name) and login (by_id).
create or replace function public.pack_override(
  p_pallet uuid, p_pass text, p_row text, p_order uuid default null,
  p_panel integer default null, p_out_of_order boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.can_override_pack() then raise exception 'Not allowed'; end if;
  return public.pack_mark_do(p_pallet, p_pass, p_row, p_order, p_panel, 'Admin override', p_out_of_order, 'override');
end $$;
revoke all on function public.pack_override(uuid, text, text, uuid, integer, boolean) from public, anon;
grant execute on function public.pack_override(uuid, text, text, uuid, integer, boolean) to authenticated;

-- ---------- 5. take back ------------------------------------------------------
-- A door cannot come off while its check tick stands: take the check back
-- first. Taking anything back on a packed pallet opens it again.
create or replace function public.pack_undo(p_mark bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m pack_marks;
begin
  if not public.can_use_packing() then raise exception 'Not allowed'; end if;
  select * into m from pack_marks where id = p_mark;
  if not found then return jsonb_build_object('ok', false, 'message', 'No such tick'); end if;
  if m.state = 'undone' then return jsonb_build_object('ok', true, 'message', 'Already taken back'); end if;
  if m.pass = 'on' and exists (select 1 from pack_marks where pallet_id = m.pallet_id and pass = 'check'
                                  and row_key = m.row_key and state = 'ok') then
    return jsonb_build_object('ok', false, 'message', 'That door has been checked. Take the check back first');
  end if;
  update pack_marks set state = 'undone', undone_at = now() where id = p_mark;
  update pallets set packed_at = null, packed_by = null where id = m.pallet_id and packed_at is not null;
  update pack_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', true, 'message', 'Taken back');
end $$;
revoke all on function public.pack_undo(bigint) from public, anon;
grant execute on function public.pack_undo(bigint) to authenticated;

-- ---------- 6. packed ----------------------------------------------------------
-- The page calls this when its last row is checked. p_rows is how many
-- packing list rows it counted; every one of them must have a check tick.
create or replace function public.pack_done(p_pallet uuid, p_rows integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare who text; k int;
begin
  if not public.can_use_packing() then raise exception 'Not allowed'; end if;
  if not exists (select 1 from pallets where id = p_pallet and cleared_at is not null) then
    return jsonb_build_object('ok', false, 'message', 'Waiting for Clearance');
  end if;
  select count(distinct row_key) into k from pack_marks where pallet_id = p_pallet and pass = 'check' and state = 'ok';
  if coalesce(p_rows, 0) < 1 or k < p_rows then
    return jsonb_build_object('ok', false, 'message', k || ' of ' || coalesce(p_rows, 0) || ' checked');
  end if;
  select name into who from profiles where id = auth.uid();
  update pallets set packed_at = coalesce(packed_at, now()), packed_by = coalesce(packed_by, who) where id = p_pallet;
  update pack_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', true, 'message', 'Packed');
end $$;
revoke all on function public.pack_done(uuid, integer) from public, anon;
grant execute on function public.pack_done(uuid, integer) to authenticated;

-- ---------- 7. cleared for packing (Tools 3.39, Andrew 20 Dec 2026) ----------
-- The admin's button on the dealer portal pallet. p_clear true clears it,
-- false takes the clearance off (a packed pallet keeps its Packed time).
create or replace function public.pallet_clear(p_pallet uuid, p_clear boolean default true)
returns jsonb language plpgsql security definer set search_path = public as $$
declare who text; pal pallets;
begin
  if not public.can_clear_pallet() then raise exception 'Not allowed'; end if;
  select * into pal from pallets where id = p_pallet;
  if not found then return jsonb_build_object('ok', false, 'message', 'That pallet is gone'); end if;
  if p_clear and not exists (select 1 from pallet_orders where pallet_id = p_pallet) then
    return jsonb_build_object('ok', false, 'message', 'There is nothing on ' || coalesce(pal.name, 'that pallet') || ' to pack');
  end if;
  select name into who from profiles where id = auth.uid();
  if p_clear then
    update pallets set cleared_at = coalesce(cleared_at, now()), cleared_by = case when cleared_at is null then coalesce(who, 'Admin') else cleared_by end
     where id = p_pallet;
  else
    update pallets set cleared_at = null, cleared_by = null where id = p_pallet;
  end if;
  update pack_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', true, 'cleared', p_clear);
end $$;
revoke all on function public.pallet_clear(uuid, boolean) from public, anon;
grant execute on function public.pallet_clear(uuid, boolean) to authenticated;

-- ---------- 8. the pallet's weight (Tools 3.40, Andrew 20 Dec 2026) ----------
-- The shop types it once the pallet is packed (every door on and checked).
-- It can be typed again to correct it; the newest wins.
create or replace function public.pack_weight(p_pallet uuid, p_lbs numeric)
returns jsonb language plpgsql security definer set search_path = public as $$
declare who text; pal pallets;
begin
  if not public.can_use_packing() then raise exception 'Not allowed'; end if;
  select * into pal from pallets where id = p_pallet;
  if not found then return jsonb_build_object('ok', false, 'message', 'That pallet is gone'); end if;
  if pal.packed_at is null then
    return jsonb_build_object('ok', false, 'message', 'Weigh pallet ' || coalesce(pal.name, '') || ' once every door is on and checked');
  end if;
  if p_lbs is null or p_lbs < 20 or p_lbs > 5000 then
    return jsonb_build_object('ok', false, 'message', 'Type the whole pallet''s weight in pounds (20 to 5000)');
  end if;
  select name into who from profiles where id = auth.uid();
  update pallets set weight_lbs = round(p_lbs, 1), weight_by = who, weight_at = now() where id = p_pallet;
  update pack_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', true, 'lbs', round(p_lbs, 1));
end $$;
revoke all on function public.pack_weight(uuid, numeric) from public, anon;
grant execute on function public.pack_weight(uuid, numeric) to authenticated;

-- An order added to, taken off or moved on a pallet that is not packed
-- takes that pallet's clearance off, and the Packing screen hears at once.
create or replace function public.pallet_orders_unclear()
returns trigger language plpgsql security definer set search_path = public as $$
declare ids uuid[] := '{}';
begin
  if tg_op in ('INSERT', 'UPDATE') then ids := ids || new.pallet_id; end if;
  if tg_op in ('DELETE', 'UPDATE') then ids := ids || old.pallet_id; end if;
  if tg_op = 'UPDATE' and new.pallet_id is not distinct from old.pallet_id
     and new.position is not distinct from old.position
     and new.order_id is not distinct from old.order_id then
    return null;
  end if;
  update pallets set cleared_at = null, cleared_by = null
   where id = any(ids) and cleared_at is not null and packed_at is null;
  if found then
    update pack_state set revision = revision + 1, changed_at = now() where id = 1;
  end if;
  return null;
end $$;
drop trigger if exists pallet_orders_unclear on public.pallet_orders;
create trigger pallet_orders_unclear after insert or update or delete on public.pallet_orders
  for each row execute function public.pallet_orders_unclear();

notify pgrst, 'reload schema';
