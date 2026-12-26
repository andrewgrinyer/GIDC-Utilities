-- =====================================================================
--  GIDC · Order Details page and Pick Hardware (Tools 3.113, 23 Dec 2026)
--
--  SAFE TO RUN TWICE. Tables are "create table if not exists", columns
--  "add column if not exists", functions "create or replace", policies and
--  triggers are dropped and made again. Nothing is deleted.
--  Needs first: sql/cutting.sql (cut_orders), the login files (profiles).
--  Reads, when they are there: ordered_lines (install date), jobs
--  (Quotation Utility job), dealer_orders (the portal copy of the order).
--
--  Andrew, 22 and 23 Dec 2026: one page for an order with all doors,
--  hardware and install details, laid out like the Access door order
--  screen, and a Pick Hardware checklist (handles, hinges, mag catches,
--  tracks, rollers, finger pulls, floor guides, flush bolts, with their
--  colour) ticked off by a bar code scan. Later the installer app's truck
--  loading list reads the same pick rows (order_detail, hw_code_match).
--
--  HARDWARE COUNTING RULES. Ours win over the numbers typed in Access
--  (Andrew 23 Dec: "the hardware rules we make here override"). They are
--  the Order Supplies rules (gidc-supplies-sync.ps1) plus Andrew 23 Dec:
--    handles      one per door, by the Access handle type: "Privacy &
--                 Dummy" = one Privacy and one Dummy; a Double Swing Dummy
--                 pair = two Dummy. Customer Supplied, finger pulls and
--                 bifold knobs are not handles here.
--    hinges       Access Hinge Quantity for each door, by size and corner,
--                 in the handle finish; Aged Bronze hinges are supplied as
--                 Matte Black (Andrew 3 Dec). They come two to a box.
--    mag catch    2 per Double Swing Dummy set, 1 per single pivot,
--                 2 per double pivot.
--    flush bolt   1 per Double Swing AST, in the handle finish.
--    tracks       bypass: the shortest of 48, 60, 72, 96 that covers the
--                 opening, two when wider than 96. Bifold: 1 single, 2
--                 double. Premium bifold track: same, and 1 per single
--                 pivot, 2 per double pivot. Barn: 1 single, 2 double.
--    roller sets  extra sets only: a 3 door bypass needs one; a second
--                 track brings two.
--    floor guide  one where two doors overlap; one guide guides both (Andrew
--                 23 Dec): 2 door = 1, 3 door = 2 (AB, BC), 4 door = 2
--                 (AB and CD, nothing in the middle).
--    finger pulls 4 for 2 or 3 bypass doors, 2 per door above that.
--                 Square pulls go on the front only, round on the back.
--    bifold knob  1 single, 2 double (Andrew 23 Dec), in the handle finish.
--    astragal     a Double Swing AST also gets an inactive (Dummy) handle for
--                 the passive door when Access names only the active handle.
--                 A blank or Customer Supplied handle type is normal (we do
--                 not always sell handles): none counted, a calm note only.
--  Dealer orders carry no hardware (Andrew 22 Dec).
--
--  WHAT IS HERE
--    can_see_order_detail()  admin, user, manufacturing, installer.
--    can_pick_hardware()     admin, user, manufacturing.
--    hw_codes          a bar code and what it is (item key), taught by staff
--                      or found by barcodelookup.com and confirmed.
--    hw_lookups        what barcodelookup.com said about a code, kept so a
--                      code is looked up once (edge function hw-code-lookup).
--    hw_pick_marks     per order and pick row: how many picked, short.
--    hw_pick_scans     every scan and hand tick, with who and when.
--    order_pick_lines(order)   the pick rows of an order, worked out.
--    order_detail(order)       header, doors, pick rows, trims.
--    order_detail_list(q)      the orders the page lists.
--    hw_code_match(code)       a scanned code to its item, or null.
--    hw_pick_scan(order, code, how)   a scan on the Pick Hardware screen.
--    hw_pick_set(order, key, qty, short, note)   a hand change.
--    hw_teach(...)             save what a code is.
--  Nothing here writes to Access.
-- =====================================================================

-- ---------- 1. who may ------------------------------------------------
-- Andrew 23 Dec: Nick (sales) needs Order Details too. Rather than a bigger
-- role, a tick for this page only: profiles.order_details (look only; picking
-- stays with the roles in can_pick_hardware).
alter table public.profiles add column if not exists order_details boolean not null default false;
update public.profiles set order_details = true where lower(email) = 'nick@grinyer.ca' and not order_details;
create or replace function public.can_see_order_detail()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid() and coalesce(p.active, true)
                    and (p.role in ('admin','user','manufacturing','installer')
                         or (p.order_details and p.role is not null and p.dealer_role is null)));
$$;
comment on function public.can_see_order_detail is
  'Who may open the Order Details page and its read functions: admin, user, manufacturing, installer, and any team login with the Order Details tick (profiles.order_details). An allowlist.';

create or replace function public.can_pick_hardware()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid() and coalesce(p.active, true)
                    and p.role in ('admin','user','manufacturing'));
$$;
comment on function public.can_pick_hardware is
  'Who may scan and tick on Pick Hardware and teach codes: admin, user, manufacturing. An allowlist.';

revoke all on function public.can_see_order_detail() from public, anon;
revoke all on function public.can_pick_hardware() from public, anon;
grant execute on function public.can_see_order_detail() to authenticated;
grant execute on function public.can_pick_hardware() to authenticated;

-- ---------- 2. tables -------------------------------------------------
create table if not exists public.hw_codes (
  code        text primary key,            -- GTIN 14 key 'G:000...' or text key 'T:...' (hwscan/scan-core.js keyOf)
  raw         text,
  item_key    text not null,               -- kind|item|colour, lower case
  kind        text not null,
  item        text not null,
  colour      text not null default '',
  pack_qty    integer not null default 1 check (pack_qty between 1 and 500),
  title       text,                        -- from barcodelookup.com when found
  photo_url   text,
  source      text not null default 'taught' check (source in ('taught','barcodelookup','schlage')),
  taught_by   uuid,
  taught_name text,
  taught_at   timestamptz not null default now()
);
create index if not exists hw_codes_item on public.hw_codes (item_key);

create table if not exists public.hw_lookups (
  code        text primary key,            -- the 12/13/14 digits looked up
  found       boolean not null,
  title       text,
  brand       text,
  mpn         text,
  category    text,
  photo_url   text,
  raw         jsonb,
  looked_up_at timestamptz not null default now()
);

create table if not exists public.hw_pick_marks (
  order_id    integer not null,            -- Access OrderID (cut_orders.access_order_id)
  line_key    text not null,
  qty_picked  integer not null default 0 check (qty_picked >= 0),
  short       boolean not null default false,
  short_note  text,
  by_id       uuid,
  by_name     text,
  updated_at  timestamptz not null default now(),
  primary key (order_id, line_key)
);

create table if not exists public.hw_pick_scans (
  id          bigserial primary key,
  order_id    integer not null,
  line_key    text,
  code        text,
  qty         integer not null default 0,
  how         text,                        -- Hand Scanner, Phone Camera, By Hand, Undo
  result      text,                        -- ok, wrong_colour, not_on_order, unknown, already, hand
  by_id       uuid default auth.uid(),
  by_name     text,
  made_at     timestamptz not null default now()
);
create index if not exists hw_pick_scans_order on public.hw_pick_scans (order_id, made_at desc);
alter table public.hw_pick_scans add column if not exists note text;   -- what an automatic match read (product name or label)

alter table public.hw_codes      enable row level security;
alter table public.hw_lookups    enable row level security;
alter table public.hw_pick_marks enable row level security;
alter table public.hw_pick_scans enable row level security;
drop policy if exists hw_codes_read on public.hw_codes;
drop policy if exists hw_lookups_read on public.hw_lookups;
drop policy if exists hw_pick_marks_read on public.hw_pick_marks;
drop policy if exists hw_pick_scans_read on public.hw_pick_scans;
create policy hw_codes_read      on public.hw_codes      for select to authenticated using (public.can_see_order_detail());
create policy hw_lookups_read    on public.hw_lookups    for select to authenticated using (public.can_see_order_detail());
create policy hw_pick_marks_read on public.hw_pick_marks for select to authenticated using (public.can_see_order_detail());
create policy hw_pick_scans_read on public.hw_pick_scans for select to authenticated using (public.can_see_order_detail());
-- every change goes through the functions below
revoke all on public.hw_codes, public.hw_lookups, public.hw_pick_marks, public.hw_pick_scans from anon;
revoke insert, update, delete on public.hw_codes, public.hw_lookups, public.hw_pick_marks, public.hw_pick_scans from authenticated;
grant select on public.hw_codes, public.hw_lookups, public.hw_pick_marks, public.hw_pick_scans to authenticated;

-- ---------- 3. small helpers -----------------------------------------
create or replace function public.hw_frac(v numeric)
returns text language plpgsql immutable as $$
declare w int; f int; n int; d int := 16;
begin
  if v is null then return ''; end if;
  w := floor(v); f := round((v - w) * 16);
  if f = 16 then w := w + 1; f := 0; end if;
  if f = 0 then return w::text; end if;
  n := f; while n % 2 = 0 loop n := n / 2; d := d / 2; end loop;
  return case when w > 0 then w || ' ' else '' end || n || '/' || d;
end $$;

create or replace function public.hw_num(t text)
returns numeric language sql immutable as $$
  select case when t ~ '^\s*-?[0-9]+(\.[0-9]+)?\s*$' then t::numeric else null end;
$$;

create or replace function public.hw_me()
returns text language sql stable security definer set search_path = public as $$
  select coalesce(nullif(p.name, ''), p.email, 'staff') from public.profiles p where p.id = auth.uid();
$$;

-- item keys: lower case, the " · " separator taken out, so a taught code
-- (hw_teach) and a pick row (order_pick_lines) always meet.
create or replace function public.hw_norm_key(k text)
returns text language sql immutable as $$ select replace(lower(k), ' · ', ' '); $$;

-- ---------- 4. the pick rows of an order ------------------------------
create or replace function public.order_pick_lines(p_order integer)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  o record; l jsonb; s jsonb; t int; q int; fin text; hfin text; n text; ht text; hn text;
  rows jsonb := '{}'::jsonb; k text; w numeric; left_w numeric; tr int[]; x int; parts text[]; p text;
  pulls int; sz text; rad numeric; corner text; hq int; extra int;
  dealer boolean;
begin
  if not public.can_see_order_detail() then raise exception 'not allowed'; end if;
  select * into o from public.cut_orders where access_order_id = p_order;
  if not found then return '[]'::jsonb; end if;
  dealer := coalesce(o.client, '') ~ '^[A-Z]{3} .*, *[0-9]+';
  if dealer then return '[]'::jsonb; end if;

  for l in select e.v from jsonb_array_elements(o.lines) e(v) loop
    if coalesce((l->>'gdl')::boolean, false) then continue; end if;
    s := coalesce(l->'sheet', '{}'::jsonb);
    t := coalesce((l->>'type_id')::int, 0);
    q := greatest(1, coalesce(round((l->>'qty')::numeric)::int, 1));
    fin := coalesce(nullif(s->>'handle_finish', ''), '');
    n := coalesce(l->>'opening', '');
    ht := coalesce(l->>'handle_type', '');
    hn := nullif(s->>'handle', '');

    -- a local "add": key -> {kind,item,colour,qty,unit,doors[],wait,note,part}
    -- (written out each time; plpgsql has no closures)

    -- handles
    if hn is not null and ht not in ('', 'Customer Supplied', 'Finger Pull Round', 'Finger Pull Square', 'BiFold Knob', 'None') then
      if position(' & ' in ht) > 0 then parts := string_to_array(ht, ' & ');
      -- Andrew 23 Dec: a door with an astragal also has an inactive handle on
      -- the passive door, even when Access names only the active one
      elsif t = 8 and ht <> 'Dummy' then parts := array[ht, 'Dummy'];
      else parts := array_fill(ht, array[case when t in (2, 7, 10) then q else 1 end]); end if;
      foreach p in array parts loop
        k := lower('handle|' || hn || ' ' || p || case when coalesce(s->>'trim_style', 'Standard') not in ('', 'Standard') then ' ' || (s->>'trim_style') || ' rose' else '' end || '|' || fin);
        rows := jsonb_set(rows, array[k], coalesce(rows->k, jsonb_build_object('kind', 'handle', 'item',
                  hn || ' ' || p || case when coalesce(s->>'trim_style', 'Standard') not in ('', 'Standard') then ' · ' || (s->>'trim_style') || ' Rose' else '' end,
                  'colour', fin, 'qty', 0, 'doors', '[]'::jsonb, 'style', s->>'handle_style',
                  'hname', hn, 'func', p, 'trim', case when coalesce(s->>'trim_style', 'Standard') not in ('', 'Standard') then s->>'trim_style' else null end,
                  'part', case p when 'Passage' then 'F10' when 'Privacy' then 'F40' when 'Dummy' then 'F170' else null end)));
        rows := jsonb_set(rows, array[k, 'qty'], to_jsonb((rows->k->>'qty')::int + 1));
        if not (rows->k->'doors') ? n then rows := jsonb_set(rows, array[k, 'doors'], (rows->k->'doors') || to_jsonb(n)); end if;
      end loop;
    end if;

    -- hinges (swing doors)
    hq := coalesce(public.hw_num(s->>'DoorHingeQuantity'), 0)::int;
    if t in (1, 2, 7, 8) and hq > 0 then
      sz := coalesce(nullif(s->>'DoorHingeSize', ''), '?');
      sz := case sz when '3.5' then '3 1/2' when '4' then '4' else sz end;
      rad := public.hw_num(s->>'DoorHingeRadius');
      corner := case when rad is null or rad = 0 then 'Square' else public.hw_frac(rad) || '" Radius' end;
      hfin := case when fin = 'Aged Bronze' then 'Matte Black' else fin end;
      k := lower('hinge|' || sz || '" hinge ' || corner || '|' || hfin);
      rows := jsonb_set(rows, array[k], coalesce(rows->k, jsonb_build_object('kind', 'hinge', 'item', sz || '" Hinge · ' || corner,
                'colour', hfin, 'qty', 0, 'doors', '[]'::jsonb, 'unit', 'Box of 2',
                'note', case when fin = 'Aged Bronze' then 'Aged Bronze hinges come as Matte Black' else null end)));
      rows := jsonb_set(rows, array[k, 'qty'], to_jsonb((rows->k->>'qty')::int + hq * q));
      if not (rows->k->'doors') ? n then rows := jsonb_set(rows, array[k, 'doors'], (rows->k->'doors') || to_jsonb(n)); end if;
    end if;

    -- flush bolt (Double Swing AST)
    if t = 8 or coalesce((l->>'flush_bolt')::boolean, false) then
      k := lower('flush_bolt|flush bolt 6" radius bottom|' || fin);
      rows := jsonb_set(rows, array[k], coalesce(rows->k, jsonb_build_object('kind', 'flush_bolt', 'item', 'Flush Bolt · 6" Radius Bottom',
                'colour', fin, 'qty', 0, 'doors', '[]'::jsonb)));
      rows := jsonb_set(rows, array[k, 'qty'], to_jsonb((rows->k->>'qty')::int + 1));
      if not (rows->k->'doors') ? n then rows := jsonb_set(rows, array[k, 'doors'], (rows->k->'doors') || to_jsonb(n)); end if;
    end if;

    -- mag catches (Andrew 23 Dec): 2 per dummy set, 1 single pivot, 2 double pivot
    x := case when t = 7 then 2 when t = 9 then 1 when t = 10 then 2 else 0 end;
    if x > 0 then
      k := 'mag_catch|mag catch|';
      rows := jsonb_set(rows, array[k], coalesce(rows->k, jsonb_build_object('kind', 'mag_catch', 'item', 'Mag Catch',
                'colour', '', 'qty', 0, 'doors', '[]'::jsonb)));
      rows := jsonb_set(rows, array[k, 'qty'], to_jsonb((rows->k->>'qty')::int + x));
      if not (rows->k->'doors') ? n then rows := jsonb_set(rows, array[k, 'doors'], (rows->k->'doors') || to_jsonb(n)); end if;
    end if;

    -- bifold, premium bifold, pivot, barn tracks (Andrew 23 Dec)
    if t in (3, 5, 9, 10, 11) then
      p := case when t = 3 then 'Bifold Track' when t = 5 then 'Barn Door Track' else 'Premium Bifold Track' end;
      x := case when t = 9 then 1 when t = 10 then 2 else q end;
      k := lower('track|' || p || '|');
      rows := jsonb_set(rows, array[k], coalesce(rows->k, jsonb_build_object('kind', 'track', 'item', p,
                'colour', '', 'qty', 0, 'doors', '[]'::jsonb)));
      rows := jsonb_set(rows, array[k, 'qty'], to_jsonb((rows->k->>'qty')::int + x));
      if not (rows->k->'doors') ? n then rows := jsonb_set(rows, array[k, 'doors'], (rows->k->'doors') || to_jsonb(n)); end if;
    end if;
    if t in (3, 11) then
      k := lower('bifold_knob|bifold knob|' || fin);
      rows := jsonb_set(rows, array[k], coalesce(rows->k, jsonb_build_object('kind', 'bifold_knob', 'item', 'Bifold Knob',
                'colour', fin, 'qty', 0, 'doors', '[]'::jsonb)));
      rows := jsonb_set(rows, array[k, 'qty'], to_jsonb((rows->k->>'qty')::int + q));
      if not (rows->k->'doors') ? n then rows := jsonb_set(rows, array[k, 'doors'], (rows->k->'doors') || to_jsonb(n)); end if;
    end if;

    -- bypass
    if t = 4 then
      w := coalesce((l->>'open_w')::numeric, public.hw_num(s->>'DoorTrackLength'), 0);
      tr := '{}';
      if w > 0 then
        left_w := w;
        while left_w > 0 loop
          x := case when left_w <= 48 then 48 when left_w <= 60 then 60 when left_w <= 72 then 72 else 96 end;
          tr := tr || x; left_w := left_w - x;
        end loop;
      end if;
      foreach x in array tr loop
        k := 'track|bypass track ' || x || '"|';
        rows := jsonb_set(rows, array[k], coalesce(rows->k, jsonb_build_object('kind', 'track', 'item', 'Bypass Track ' || x || '"',
                  'colour', '', 'qty', 0, 'doors', '[]'::jsonb)));
        rows := jsonb_set(rows, array[k, 'qty'], to_jsonb((rows->k->>'qty')::int + 1));
        if not (rows->k->'doors') ? n then rows := jsonb_set(rows, array[k, 'doors'], (rows->k->'doors') || to_jsonb(n)); end if;
      end loop;
      extra := greatest(0, (q - 2) - (greatest(coalesce(array_length(tr, 1), 1), 1) - 1) * 2);
      if extra > 0 then
        k := 'roller|extra roller set|';
        rows := jsonb_set(rows, array[k], coalesce(rows->k, jsonb_build_object('kind', 'roller', 'item', 'Extra Roller Set',
                  'colour', '', 'qty', 0, 'doors', '[]'::jsonb)));
        rows := jsonb_set(rows, array[k, 'qty'], to_jsonb((rows->k->>'qty')::int + extra));
        if not (rows->k->'doors') ? n then rows := jsonb_set(rows, array[k, 'doors'], (rows->k->'doors') || to_jsonb(n)); end if;
      end if;
      k := 'floor_guide|floor guide|';
      rows := jsonb_set(rows, array[k], coalesce(rows->k, jsonb_build_object('kind', 'floor_guide', 'item', 'Floor Guide',
                'colour', '', 'qty', 0, 'doors', '[]'::jsonb)));
      rows := jsonb_set(rows, array[k, 'qty'], to_jsonb((rows->k->>'qty')::int + case when q <= 2 then 1 else 2 end));
      if not (rows->k->'doors') ? n then rows := jsonb_set(rows, array[k, 'doors'], (rows->k->'doors') || to_jsonb(n)); end if;
      pulls := case when q <= 3 then 4 else 2 * q end;
      foreach p in array (case when ht = 'Finger Pull Square' then array['Square', 'Round'] else array['Round'] end) loop
        x := case when ht = 'Finger Pull Square' then pulls / 2 else pulls end;
        k := lower('finger_pull|finger pull ' || p || '|' || fin);
        rows := jsonb_set(rows, array[k], coalesce(rows->k, jsonb_build_object('kind', 'finger_pull',
                  'item', 'Finger Pull ' || p || case when ht = 'Finger Pull Square' then case p when 'Square' then ' (Front)' else ' (Back)' end else '' end,
                  'colour', fin, 'qty', 0, 'doors', '[]'::jsonb)));
        rows := jsonb_set(rows, array[k, 'qty'], to_jsonb((rows->k->>'qty')::int + x));
        if not (rows->k->'doors') ? n then rows := jsonb_set(rows, array[k, 'doors'], (rows->k->'doors') || to_jsonb(n)); end if;
      end loop;
    end if;
  end loop;

  -- item_key = kind|item|colour lower case, " · " taken out: what a bar code is saved against
  return coalesce((
    select jsonb_agg(v || jsonb_build_object('line_key', p_order || '|' || ik, 'item_key', ik,
             'picked', coalesce(m.qty_picked, 0), 'short', coalesce(m.short, false), 'short_note', m.short_note,
             'picked_by', m.by_name, 'picked_at', m.updated_at)
           order by array_position(array['handle','hinge','mag_catch','flush_bolt','track','roller','floor_guide','finger_pull','bifold_knob'], v->>'kind'), v->>'item', v->>'colour')
      from (select v, public.hw_norm_key((v->>'kind') || '|' || (v->>'item') || '|' || coalesce(v->>'colour', '')) as ik
              from jsonb_each(rows) e(key, v)) z
      left join public.hw_pick_marks m on m.order_id = p_order and m.line_key = p_order || '|' || z.ik), '[]'::jsonb);
end $$;

-- ---------- 5. the whole order ----------------------------------------
-- door lines in the order of the Access door order screen (opening number)
create or replace function public.order_lines_sorted(p_lines jsonb)
returns jsonb language sql immutable set search_path = public as $$
  select coalesce(jsonb_agg(x order by coalesce(nullif(substring(x->>'opening' from '^[0-9]+'), ''), '0')::int, x->>'opening', (x->>'id')), '[]'::jsonb)
    from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) x
$$;

-- the closets on an order (Andrew 24 Dec): the closet PDFs the server copies
-- from the customer's folder (install_closet_files, sql/installer.sql) and
-- the Quotation Utility's closet count
create or replace function public.order_closets(p_order integer, p_count integer default 0)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare fs jsonb := '[]'::jsonb; k boolean := false; chk timestamptz; fnd boolean;
begin
  begin
    select coalesce(jsonb_agg(jsonb_build_object('name', c.name, 'path', c.path, 'saved_at', c.saved_at) order by c.name), '[]'::jsonb) into fs
      from install_closet_files c where c.order_id = p_order;
  exception when undefined_table then fs := '[]'::jsonb; end;
  -- when the server last compared the copies with the job folder (Andrew 24 Dec:
  -- "mark draft ... I'd hate for the drawings to be updated on the server and not on the app")
  begin
    execute 'select checked_at, folder_found from public.install_closet_checks where order_id = $1' into chk, fnd using p_order;
  exception when undefined_table or undefined_column then chk := null; fnd := null; end;
  begin select 'closets' = any(l.kinds) into k from order_list l where l.order_id = p_order;
  exception when undefined_table then k := false; end;
  if jsonb_array_length(fs) = 0 and coalesce(p_count, 0) = 0 and not coalesce(k, false) then return null; end if;
  return jsonb_build_object('count', coalesce(p_count, 0), 'sold', coalesce(k, false), 'files', fs,
                            'checked_at', chk, 'folder_found', fnd);
end $$;
revoke all on function public.order_closets(integer, integer) from public, anon, authenticated;

create or replace function public.order_detail(p_order integer)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare o record; inst date; j jsonb; f jsonb; trims jsonb; hw_ord text; more jsonb;
begin
  if not public.can_see_order_detail() then raise exception 'not allowed'; end if;
  select * into o from public.cut_orders where access_order_id = p_order;
  if not found then return null; end if;
  -- the door lines Cutting does not carry (GDL doors), from the order list (Andrew 24 Dec)
  begin
    select coalesce(jsonb_agg(x || '{"listed": true}'::jsonb), '[]'::jsonb) into more
      from public.order_list ol, jsonb_array_elements(ol.lines) x
     where ol.order_id = p_order
       and not exists (select 1 from jsonb_array_elements(o.lines) c where (c->>'id') = (x->>'id'));
  exception when undefined_table or undefined_column then more := '[]'::jsonb; end;

  begin
    select max(install_date) into inst from public.ordered_lines where access_order_id = p_order;
    select case when bool_or(status = 'received') then 'Received' when bool_or(status = 'ordered') then 'Ordered'
                when count(*) > 0 then 'Not Ordered' else null end
      into hw_ord from public.ordered_lines where access_order_id = p_order and kind = 'hardware';
  exception when undefined_table or undefined_column then inst := null; hw_ord := null; end;

  begin
    select jsonb_build_object('email', data->>'email', 'phone', data->>'phone', 'sales_rep', coalesce(data->>'salesRep', owner_name),
             'condo', coalesce(data->>'condo', '') = 'true', 'note', data->>'note', 'closets', case when data->>'closetCount' ~ '^[0-9]+$' then (data->>'closetCount')::int else 0 end,
             'doc_type', data->>'docType', 'job_id', id)
      into j from public.jobs where access_order_no = o.order_no order by updated desc nulls last limit 1;
  exception when undefined_table or undefined_column or invalid_text_representation then j := null; end;

  begin
    select jsonb_build_object('portal_id', d.id, 'rows', (
             select jsonb_agg(jsonb_build_object('opening', r->>'opening', 'handing', r->>'handing', 'swing', r->>'swing',
                      'install', r->'install', 'final', r->'final'))
               from jsonb_array_elements(coalesce(d.form->'rows', '[]'::jsonb)) r))
      into f from public.dealer_orders d where d.access_order_no = o.order_no order by d.updated_at desc nulls last limit 1;
  exception when undefined_table or undefined_column then f := null; end;

  select coalesce(jsonb_agg(jsonb_build_object('door_order_id', (l->>'id')::int, 'opening', l->>'opening', 'location', l->>'location',
           'bump_stops', coalesce((l->>'bump_stops')::boolean, false), 'bump_l', l->'bump_l', 'bump_r', l->'bump_r',
           'valance', l->'valance', 'floor_strip', coalesce((l->>'floor_strip')::boolean, false),
           'pine', coalesce((l->'sheet'->>'DoorAddPine')::boolean, false))), '[]'::jsonb)
    into trims from jsonb_array_elements(o.lines) l
   where coalesce((l->>'bump_stops')::boolean, false) or coalesce((l->>'valance')::numeric, 0) > 0 or coalesce((l->>'floor_strip')::boolean, false);

  return jsonb_build_object(
    'header', jsonb_build_object('order_id', o.access_order_id, 'order_no', o.order_no, 'client', o.client,
       'address', o.info->>'address', 'phone', coalesce(nullif(o.info->>'phone', ''), j->>'phone'), 'email', j->>'email',
       'status', o.order_status, 'sold', o.info->>'sold', 'cut', o.cut_date, 'install', inst,
       'dealer', coalesce(o.client, '') ~ '^[A-Z]{3} .*, *[0-9]+', 'folder_found', o.folder_found, 'pulled_at', o.pulled_at,
       'hardware_ordered', hw_ord, 'supply', jsonb_strip_nulls(jsonb_build_object('doors', public.order_supply_eta(o.order_no, 'doors'),
          'gdl', public.order_supply_eta(o.order_no, 'gdl'), 'handles', public.order_supply_eta(o.order_no, 'handles')))),
    'job', j, 'portal', f,
    'doors', public.order_lines_sorted(o.lines || coalesce(more, '[]'::jsonb)),
    'closets', public.order_closets(p_order, coalesce((j->>'closets')::int, 0)),
    'picks', public.order_pick_lines(p_order),
    'pick_notes', (select coalesce(jsonb_agg(jsonb_build_object('opening', l->>'opening', 'location', l->>'location',
                      'note', case when coalesce(l->>'handle_type', '') = 'Customer Supplied' then 'Customer Supplied Handles' else 'No Handles Sold' end)
                      order by e.i), '[]'::jsonb)
                     from jsonb_array_elements(o.lines) with ordinality e(l, i)
                    where coalesce((l->>'type_id')::int, 0) in (1, 2, 7, 8)
                      and (coalesce(l->>'handle_type', '') in ('', 'Customer Supplied', 'None') or nullif(l->'sheet'->>'handle', '') is null)),
    'trims', trims);
end $$;

-- ---------- 5a. supplier order status and ETA (Andrew 23 Dec) --------
-- "we also need to add the hardware order status eta ... this will pull
-- from the hardware order tool ... also the door arrival eta": read from
-- the supplier tools in sql/supplier-orders.sql, one answer per kind:
-- 'doors' (Elmira door orders), 'gdl' (Concept SGA) and 'handles' (Cedar
-- Shoppe or Elmira, chosen per order). The ETA is a date an ADMIN approved
-- (Andrew 22 Dec: only Grinyer admins confirm a date, nothing goes into
-- Access before that), else the Access Arrival Date (doors and GDL), which
-- only ever moves after an admin approves. A newer date still waiting for
-- an admin is flagged, never shown as the ETA. Hinges, tracks, mag catches
-- and the rest come from our own stock and have no order.
drop function if exists public.order_hw_eta(text);
create or replace function public.order_supply_eta(p_order_no text, p_kind text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a record; v text; eta record; pend boolean := false; ship text; st text; nrec int := 0; ndoor int := 0;
begin
  begin
    select * into a from public.sup_access x where x.kind = p_kind and x.order_no = p_order_no;
    if not found then return null; end if;
    v := a.vendor;
    if p_kind = 'handles' then
      select coalesce((select c.vendor from public.sup_choice c where c.kind = 'handles' and c.order_no = p_order_no), a.vendor) into v;
    end if;
    if v is not null then
      select d.value, d.value_text into eta
        from public.sup_dates d join public.sup_orders o on o.id = d.sup_order
       where o.kind = p_kind and o.vendor = v and upper(o.po) = upper(a.po) and not o.hidden and d.status = 'approved'
       order by d.decided_at desc nulls last, d.id desc limit 1;
      select exists (select 1 from public.sup_dates d join public.sup_orders o on o.id = d.sup_order
                      where o.kind = p_kind and o.vendor = v and upper(o.po) = upper(a.po) and not o.hidden and d.status = 'pending') into pend;
      select o.shipping into ship from public.sup_orders o
       where o.kind = p_kind and o.vendor = v and upper(o.po) = upper(a.po) and not o.hidden
       order by (o.sales_order is null), o.id desc limit 1;
    end if;
    select coalesce(sum(coalesce((l->>'qty')::numeric, 1)), 0)::int,
           coalesce(sum(case when coalesce((l->>'rec')::boolean, false) then coalesce((l->>'qty')::numeric, 1) else 0 end), 0)::int
      into ndoor, nrec from jsonb_array_elements(coalesce(a.lines, '[]'::jsonb)) l;
  exception when undefined_table or undefined_column or invalid_text_representation then return null;
  end;
  st := case when a.received then 'Received'
             when not a.sent then 'Not Ordered Yet'
             when p_kind = 'handles' and v is null then 'Ordered, Supplier Not Chosen'
             when ship ~* 'partial' then 'Partial Shipped'
             when ship ~* '^shipped' then 'Shipped'
             when ship ~* 'ready' then 'Ready To Ship'
             when nrec > 0 then 'Partly Received'
             else 'Ordered' end;
  return jsonb_build_object('kind', p_kind, 'status', st, 'vendor', v, 'po', a.po, 'sent', a.sent, 'received', a.received,
           'eta', coalesce(eta.value, case when p_kind <> 'handles' and eta.value_text is null then a.arrival end),
           'eta_text', eta.value_text, 'eta_from', case when eta.value is not null or eta.value_text is not null then 'approved'
                                                        when p_kind <> 'handles' and a.arrival is not null then 'access' end,
           'pending', pend, 'shipping', ship, 'lines', ndoor, 'lines_received', nrec, 'ordered_on', a.ordered_on);
end $$;
revoke all on function public.order_supply_eta(text, text) from public, anon, authenticated;

-- ---------- 5b. door drawings on the order page (Andrew 23 Dec) --------
-- "I want a link at each door that opens the drawing": the order page draws
-- each door the way Cutting does, with nothing to scan. It needs the job
-- folder PDFs (swing doors) and the three ticks Cutting reads from the
-- dealer portal order and the measurement job. Same queries as
-- cut_mid_pulls, cut_build_down and cut_mini_valance, for one order, for
-- whoever may see the order page.
create or replace function public.order_drawing_info(p_order integer)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare files jsonb := '{}'; mid jsonb := '[]'; bd jsonb := '[]'; mv jsonb := '[]';
begin
  if not public.can_see_order_detail() then raise exception 'not allowed'; end if;
  begin
    select coalesce(jsonb_object_agg(f.path, f.sha), '{}'::jsonb) into files from public.cut_files f where f.path like p_order::text || '/%';
  exception when undefined_table or undefined_column then files := '{}'; end;
  begin
    select coalesce(jsonb_agg(distinct r ->> 'opening'), '[]'::jsonb) into mid
      from public.dealer_orders o, jsonb_array_elements(coalesce(o.form -> 'rows', '[]'::jsonb)) r
     where o.access_order_id::text = p_order::text and coalesce(r ->> 'doorType', '') ~* 'bypass'
       and case r -> 'final' ->> 'midPulls' when 'yes' then true when 'no' then false
                else coalesce((r -> 'sold' ->> 'midPulls')::boolean, false) end;
    select coalesce(jsonb_agg(distinct r ->> 'opening'), '[]'::jsonb) into mv
      from public.dealer_orders o, jsonb_array_elements(coalesce(o.form -> 'rows', '[]'::jsonb)) r
     where o.access_order_id::text = p_order::text and coalesce(r ->> 'doorType', '') ~* 'bifold' and r -> 'final' ->> 'miniValance' = 'yes';
  exception when undefined_table or undefined_column or invalid_text_representation then null; end;
  begin
    select coalesce(jsonb_agg(distinct op ->> 'number'), '[]'::jsonb) into bd
      from public.measurement_portal_orders m
      join public.dealer_orders o on o.id = m.order_id
      join public.jobs j on j.id = m.job_id,
           jsonb_array_elements(coalesce(j.data -> 'openings', '[]'::jsonb)) op,
           jsonb_array_elements(coalesce(op -> 'options', '[]'::jsonb)) v
     where o.access_order_id::text = p_order::text
       and coalesce((v ->> 'include')::boolean, false)
       and coalesce(v -> 'v' ->> 'doorType', '') ~* 'bypass'
       and coalesce((v -> 'v' ->> 'valance')::boolean, false);
  exception when undefined_table or undefined_column or invalid_text_representation then null; end;
  return jsonb_build_object('files', files, 'mid', mid, 'build_down', bd, 'mini_valance', mv);
end $$;
revoke all on function public.order_drawing_info(integer) from public, anon;
grant execute on function public.order_drawing_info(integer) to authenticated;

-- the job folder PDFs: whoever may see the order page may open them too
-- (Cutting's own read policy, can_use_cutting(), stays as it is)
do $$ begin
  if exists (select 1 from information_schema.tables where table_schema = 'storage' and table_name = 'objects') then
    drop policy if exists order_page_drawings_read on storage.objects;
    create policy order_page_drawings_read on storage.objects for select to authenticated
      using (bucket_id = 'cut-drawings' and public.can_see_order_detail());
    -- closet PDFs too (Andrew 24 Dec), the installer app's own rule stays as it is
    drop policy if exists order_page_closets_read on storage.objects;
    create policy order_page_closets_read on storage.objects for select to authenticated
      using (bucket_id = 'install-closets' and public.can_see_order_detail());
  end if;
end $$;

-- ---------- 6. the list -----------------------------------------------
-- ---------- 6b. every retail order (Andrew 23 Dec) -------------------
-- "the order board needs to have all orders, doors, gdl's and
-- closets...just not show the dealer orders". The list read only
-- cut_orders, so GDL only and closet only orders never showed. order_list
-- is filled by the read only server program
-- powershell/gidc-order-list-sync.ps1 through the order-list-sync edge
-- function: every retail order sold in the last 24 months, open or
-- finished. A dealer order (Access sale type 4 Deal Doors, or a dealer tag
-- on the last name) arrives as its order id only and is never listed.
-- Hiding dealer orders is for this list only.
create table if not exists public.order_list (
  order_id   integer primary key,       -- Access Orders.OrderID
  dealer     boolean not null default false,
  order_no   text,
  client     text,
  address    text,
  status     text,
  status_id  integer,
  sold       date,
  install    date,
  completed  date,
  sale_type  integer,
  kinds      text[] not null default '{}',
  doors      integer not null default 0,
  gdl_doors  integer not null default 0
);
-- Andrew 24 Dec "show all the doors and closets": the door lines of every
-- open retail order, from the server program, so an order with no cut date
-- (and GDL doors, which Cutting leaves out) still lists every door.
alter table public.order_list add column if not exists lines jsonb not null default '[]'::jsonb;
create table if not exists public.order_list_state (
  id         integer primary key default 1 check (id = 1),
  loaded_at  timestamptz,
  orders     integer not null default 0,
  last_seen  timestamptz
);
insert into public.order_list_state (id) values (1) on conflict (id) do nothing;
-- no policies: read only through the functions below
alter table public.order_list enable row level security;
alter table public.order_list_state enable row level security;

-- server only (the edge function calls it with the service key). p_orders null = heartbeat.
create or replace function public.order_list_load(p_orders jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare n int := 0;
begin
  update order_list_state set last_seen = now() where id = 1;
  if p_orders is null then return jsonb_build_object('ok', true); end if;
  if jsonb_typeof(p_orders) <> 'array' then raise exception 'orders must be a list'; end if;
  if jsonb_array_length(p_orders) = 0 then raise exception 'an empty list is refused, the old one is kept'; end if;
  delete from order_list where true;
  insert into order_list (order_id, dealer, order_no, client, address, status, status_id, sold, install, completed, sale_type, kinds, doors, gdl_doors, lines)
  select (o->>'order_id')::int, coalesce((o->>'dealer')::boolean, false),
         case when coalesce((o->>'dealer')::boolean, false) then null else o->>'order_no' end,
         case when coalesce((o->>'dealer')::boolean, false) then null else o->>'client' end,
         case when coalesce((o->>'dealer')::boolean, false) then null else o->>'address' end,
         o->>'status', nullif(o->>'status_id', '')::int,
         nullif(o->>'sold', '')::date, nullif(o->>'install', '')::date, nullif(o->>'completed', '')::date,
         nullif(o->>'sale_type', '')::int,
         coalesce(array(select jsonb_array_elements_text(case when jsonb_typeof(o->'kinds') = 'array' then o->'kinds' else '[]'::jsonb end)), '{}'),
         coalesce(nullif(o->>'doors', '')::int, 0), coalesce(nullif(o->>'gdl_doors', '')::int, 0),
         case when not coalesce((o->>'dealer')::boolean, false) and jsonb_typeof(o->'lines') = 'array' then o->'lines' else '[]'::jsonb end
    from jsonb_array_elements(p_orders) o
   where (o->>'order_id') is not null
  on conflict (order_id) do nothing;
  get diagnostics n = row_count;
  update order_list_state set loaded_at = now(), orders = n where id = 1;
  return jsonb_build_object('loaded', n);
end $$;
revoke all on function public.order_list_load(jsonb) from public, anon, authenticated;

-- one helper for "is this a dealer order", so every page asks the same way.
-- Access first (sale type 4 or a dealer tag, from the server program); before
-- the first load, the old name pattern on the Cutting row.
create or replace function public.order_is_dealer(p_order integer)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select l.dealer from public.order_list l where l.order_id = p_order),
                  (select coalesce(c.client, '') ~ '^[A-Z]{3} .*, *[0-9]+' from public.cut_orders c where c.access_order_id = p_order),
                  false);
$$;
revoke all on function public.order_is_dealer(integer) from public, anon;
grant execute on function public.order_is_dealer(integer) to authenticated;

-- the list. With no search: every OPEN retail order, plus orders cut in the
-- last 3 weeks or later (as before). With a search: any retail order sold
-- in the last 24 months, finished ones too.
create or replace function public.order_detail_list(p_q text default null, p_from date default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare words text[]; res jsonb;
begin
  if not public.can_see_order_detail() then raise exception 'not allowed'; end if;
  words := array_remove(regexp_split_to_array(lower(coalesce(p_q, '')), '\s+'), '');
  with a as (
    select coalesce(l.order_id, c.access_order_id) as order_id,
           coalesce(l.order_no, c.order_no) as order_no, coalesce(l.client, c.client) as client,
           coalesce(nullif(l.address, ''), c.info->>'address') as address, coalesce(l.status, c.order_status) as status,
           c.cut_date as cut, l.sold, l.install,
           case when c.access_order_id is null then null else jsonb_array_length(c.lines) end as openings,
           coalesce(l.kinds, case when c.access_order_id is null then '{}'::text[]
                                  when exists (select 1 from jsonb_array_elements(c.lines) x where not coalesce((x->>'gdl')::boolean, false))
                                   and exists (select 1 from jsonb_array_elements(c.lines) x where coalesce((x->>'gdl')::boolean, false)) then array['doors','gdl']
                                  when exists (select 1 from jsonb_array_elements(c.lines) x where coalesce((x->>'gdl')::boolean, false)) then array['gdl']
                                  else array['doors'] end) as kinds,
           coalesce(l.doors, 0) as doors, coalesce(l.gdl_doors, 0) as gdl_doors,
           c.access_order_id is not null as has_lines,
           coalesce(l.status, c.order_status, '') !~* 'complet|cancel|invoic' as open,
           coalesce(l.dealer, coalesce(c.client, '') ~ '^[A-Z]{3} .*, *[0-9]+') as dealer
      from public.order_list l
      full join public.cut_orders c on c.access_order_id = l.order_id
  )
  select coalesce(jsonb_agg(jsonb_build_object('order_id', a.order_id, 'order_no', a.order_no, 'client', a.client, 'status', a.status,
             'cut', a.cut, 'sold', a.sold, 'install', a.install, 'address', a.address, 'openings', a.openings,
             'kinds', to_jsonb(a.kinds), 'doors', a.doors, 'gdl_doors', a.gdl_doors, 'has_lines', a.has_lines, 'open', a.open,
             'picked', (select coalesce(sum(m.qty_picked), 0) from public.hw_pick_marks m where m.order_id = a.order_id),
             'short', (select count(*) from public.hw_pick_marks m where m.order_id = a.order_id and m.short))
           order by coalesce(a.cut, a.install, a.sold) desc nulls last, a.order_id desc), '[]'::jsonb)
    into res
    from (select * from a
           where not a.dealer
             and ((cardinality(words) = 0 and (a.open or a.cut >= coalesce(p_from, current_date - 21)))
               or (cardinality(words) > 0 and not exists (
                     select 1 from unnest(words) w
                      where position(w in lower(coalesce(a.order_no, '') || ' ' || coalesce(a.client, '') || ' ' || coalesce(a.address, '') || ' ' ||
                                     coalesce(a.status, '') || ' ' || array_to_string(a.kinds, ' '))) = 0)))
           order by coalesce(a.cut, a.install, a.sold) desc nulls last limit 600) a;
  return res;
end $$;
revoke all on function public.order_detail_list(text, date) from public, anon;
grant execute on function public.order_detail_list(text, date) to authenticated;

-- the order page for an order that is not on the Cutting schedule (a GDL
-- only or closet only order, or doors with no Schedule Cut Date yet): the
-- header from order_list, no door lines. Orders on the schedule are as before.
create or replace function public.order_detail_lite(p_order integer)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare l record; j jsonb; inst date;
begin
  if not public.can_see_order_detail() then raise exception 'not allowed'; end if;
  select * into l from public.order_list where order_id = p_order and not dealer;
  if not found then return null; end if;
  begin
    select jsonb_build_object('email', data->>'email', 'phone', data->>'phone', 'sales_rep', coalesce(data->>'salesRep', owner_name),
             'condo', coalesce(data->>'condo', '') = 'true', 'note', data->>'note', 'closets', case when data->>'closetCount' ~ '^[0-9]+$' then (data->>'closetCount')::int else 0 end,
             'doc_type', data->>'docType', 'job_id', id)
      into j from public.jobs where access_order_no = l.order_no order by updated desc nulls last limit 1;
  exception when undefined_table or undefined_column or invalid_text_representation then j := null; end;
  return jsonb_build_object(
    'header', jsonb_build_object('order_id', l.order_id, 'order_no', l.order_no, 'client', l.client, 'address', l.address,
       'phone', j->>'phone', 'email', j->>'email', 'status', l.status, 'sold', l.sold, 'cut', null, 'install', l.install,
       'dealer', false, 'kinds', to_jsonb(l.kinds), 'doors_sold', l.doors, 'gdl_doors', l.gdl_doors, 'lite', true,
       'pulled_at', (select loaded_at from public.order_list_state where id = 1),
       'supply', jsonb_strip_nulls(jsonb_build_object('doors', public.order_supply_eta(l.order_no, 'doors'),
          'gdl', public.order_supply_eta(l.order_no, 'gdl'), 'handles', public.order_supply_eta(l.order_no, 'handles')))),
    'job', j, 'portal', null, 'doors', public.order_lines_sorted(l.lines),
    'closets', public.order_closets(p_order, coalesce((j->>'closets')::int, 0)), 'picks', '[]'::jsonb, 'pick_notes', '[]'::jsonb, 'trims', '[]'::jsonb);
end $$;
revoke all on function public.order_detail_lite(integer) from public, anon;
grant execute on function public.order_detail_lite(integer) to authenticated;

-- ---------- 7. codes --------------------------------------------------
create or replace function public.hw_code_match(p_code text)
returns jsonb language sql stable security definer set search_path = public as $$
  select case when public.can_see_order_detail() then (
    select to_jsonb(c) - 'taught_by' from public.hw_codes c where c.code = p_code) end;
$$;

create or replace function public.hw_teach(p_code text, p_raw text, p_kind text, p_item text, p_colour text,
                                           p_pack_qty integer default 1, p_title text default null, p_photo text default null,
                                           p_source text default 'taught')
returns jsonb language plpgsql security definer set search_path = public as $$
declare k text;
begin
  if not public.can_pick_hardware() then raise exception 'not allowed'; end if;
  if coalesce(p_code, '') = '' or coalesce(p_kind, '') = '' or coalesce(p_item, '') = '' then raise exception 'code, kind and item are needed'; end if;
  k := public.hw_norm_key(p_kind || '|' || p_item || '|' || coalesce(p_colour, ''));
  insert into public.hw_codes (code, raw, item_key, kind, item, colour, pack_qty, title, photo_url, source, taught_by, taught_name, taught_at)
  values (p_code, p_raw, k, p_kind, p_item, coalesce(p_colour, ''), greatest(1, coalesce(p_pack_qty, 1)), p_title, p_photo,
          case when p_source in ('taught','barcodelookup','schlage') then p_source else 'taught' end, auth.uid(), public.hw_me(), now())
  on conflict (code) do update set raw = excluded.raw, item_key = excluded.item_key, kind = excluded.kind, item = excluded.item,
    colour = excluded.colour, pack_qty = excluded.pack_qty, title = coalesce(excluded.title, hw_codes.title),
    photo_url = coalesce(excluded.photo_url, hw_codes.photo_url), source = excluded.source,
    taught_by = excluded.taught_by, taught_name = excluded.taught_name, taught_at = now();
  return (select to_jsonb(c) - 'taught_by' from public.hw_codes c where c.code = p_code);
end $$;

-- ---------- 7b. automatic matching (Andrew 23 Dec) -----------------------
-- "it's asking for items to be added ... this should be automatic ... that's
-- why we paid for the look up service". A code nobody taught is matched from
-- what barcodelookup.com said (hw_lookups) or, later, from the item number
-- read off the box label: the product is broken into kind, handle style,
-- function, finish, trim (and hinge size and corner), then held against the
-- order's pick rows. One fit = ticked; a combined Passage/Privacy box fills
-- whichever of the two still needs one. Nothing is guessed: a finish the
-- product does not state is never assumed. Nothing is saved in hw_codes, so
-- a code stays a fact about the box, never about one order.
create or replace function public.hw_finish_name(p text)
returns text language sql immutable as $$
  select case p when '622' then 'Matte Black' when '716' then 'Aged Bronze' when '619' then 'Satin Nickel'
                when '608' then 'Satin Brass' when '625' then 'Bright Chrome' when '626' then 'Satin Chrome'
                when '605' then 'Bright Brass' when '613' then 'Oil Rubbed Bronze' when '609' then 'Antique Brass'
                when '643' then 'Aged Bronze' else null end;
$$;
-- Schlage style and trim codes in the item number (FC21 DMP 622 RWD = Custom
-- combined, Dempsey, Matte Black, Rosewood). Only names we sell or have seen.
create or replace function public.hw_style_name(p text)
returns text language sql immutable as $$
  select case p when 'LAT' then 'Latitude' when 'DMP' then 'Dempsey' when 'ACC' then 'Accent' when 'MER' then 'Merano'
                when 'JAZ' then 'Jazz' when 'LON' then 'Longitude' when 'SIE' then 'Siena' when 'ELR' then 'Eller'
                when 'BWE' then 'Bowery' when 'PLY' then 'Plymouth' when 'GEO' then 'Georgian' when 'BEL' then 'Bell'
                when 'BRK' then 'Brookshire' when 'ALX' then 'Alexandria' when 'AND' then 'Andover' when 'WTN' then 'Whitney'
                when 'MAN' then 'Manhattan' when 'NBK' then 'Northbrook' when 'SEV' then 'Seville' else null end;
$$;
create or replace function public.hw_trim_name(p text)
returns text language sql immutable as $$
  select case p when 'COL' then 'Collins' when 'RWD' then 'Rosewood' when 'KIN' then 'Kinsler' when 'CEN' then 'Century'
                when 'ALD' then 'Alden' when 'CAM' then 'Camelot' when 'ADD' then 'Addison' when 'UPL' then 'Upland'
                when 'GRW' then 'Greenwich' when 'ROS' then 'Round' when 'MER' then 'Merano'
                -- Upland is ULD on Schlage boxes (Cichon, 23 Dec: F10LAT622ULD)
                when 'ULD' then 'Upland' else null end;
$$;

-- what one product is, from its item number, title and colour words
create or replace function public.hw_product(p_mpn text, p_title text, p_colour text default null)
returns jsonb language plpgsql immutable as $$
declare up text := upper(regexp_replace(coalesce(p_mpn, ''), '[^A-Za-z0-9]', '', 'g'));
        tl text := lower(coalesce(p_title, '') || ' ' || coalesce(p_colour, ''));
        m text[]; kind text; style text; funcs text[]; fin text; trm text; custom boolean := false;
        sz text; corner text; f text; len int;
begin
  -- finish words: whole names only ("bronze" alone says nothing)
  foreach f in array array['Matte Black','Aged Bronze','Satin Nickel','Satin Brass','Bright Chrome','Satin Chrome','Bright Brass','Oil Rubbed Bronze','Antique Brass'] loop
    if position(lower(f) in tl) > 0 then fin := coalesce(fin, f); if fin <> f then fin := '?'; end if; end if;
  end loop;
  if fin = '?' then fin := null; end if;
  m := regexp_match(up, '^(FC?)(\d{2,3})([A-Z]{3})(\d{3})([A-Z]{3})?');
  if m is not null then
    kind := 'handle'; custom := m[1] = 'FC';
    funcs := case m[2] when '10' then array['Passage'] when '40' then array['Privacy'] when '170' then array['Dummy']
                       when '172' then array['Dummy'] when '21' then array['Passage','Privacy'] else null end;
    style := public.hw_style_name(m[3]);
    fin := coalesce(public.hw_finish_name(m[4]), fin);
    trm := public.hw_trim_name(m[5]);
  end if;
  if kind is null and tl ~ '(lever|knob|door handle|handleset)' and tl !~ 'bifold' then kind := 'handle'; end if;
  if kind = 'handle' then
    if style is null then
      foreach f in array array['Latitude','Dempsey','Accent','Merano','Jazz','Longitude','Siena','Eller','Bowery','Plymouth','Georgian','Bell','Brookshire','Alexandria','Andover','Whitney','Manhattan','Northbrook','Seville'] loop
        if tl ~ ('\m' || lower(f) || '\M') then style := coalesce(style, f); end if;
      end loop;
    end if;
    if funcs is null then
      funcs := case when tl ~ 'passage' and tl ~ 'privacy' then array['Passage','Privacy']
                    when tl ~ '(privacy|bed (and|&) bath)' then array['Privacy']
                    when tl ~ '(passage|hall (and|&) closet)' then array['Passage']
                    when tl ~ '(dummy|non-turning|non turning)' then array['Dummy'] end;
    end if;
    if trm is null then
      foreach f in array array['Collins','Rosewood','Kinsler','Century','Alden','Camelot','Addison','Upland','Greenwich'] loop
        if tl ~ ('\m' || lower(f) || '\M') then trm := coalesce(trm, f); end if;
      end loop;
    end if;
    custom := custom or tl ~ 'schlage custom';
  elsif tl ~ 'hinge' then
    kind := 'hinge';
    sz := case when tl ~ '3[ -]?1/2|3\.5' then '3 1/2' when tl ~ '\m4(\.0)?\s*(in|"|inch|x)' then '4' when tl ~ '\m3(\.0)?\s*(in|"|inch|x)' then '3' end;
    corner := case when tl ~ '5/8' then '5/8" Radius' when tl ~ '1/4' then '1/4" Radius' when tl ~ 'square' then 'Square' end;
  elsif tl ~ '(magnetic catch|mag catch)' then kind := 'mag_catch';
  elsif tl ~ 'flush bolt' then kind := 'flush_bolt';
  elsif tl ~ 'floor guide' then kind := 'floor_guide';
  elsif tl ~ 'finger pull' then kind := 'finger_pull';
  elsif tl ~ 'roller' then kind := 'roller';
  elsif tl ~ 'track' then kind := 'track';
    len := (regexp_match(tl, '(\d{2})\s*(in|"|inch)'))[1]::int;
  elsif tl ~ 'knob' then kind := 'bifold_knob';
  end if;
  return jsonb_strip_nulls(jsonb_build_object('kind', kind, 'style', style, 'funcs', to_jsonb(funcs), 'finish', fin, 'trim', trm,
           'custom', custom, 'size', sz, 'corner', corner, 'length', len,
           'round', case when kind = 'finger_pull' and tl ~ 'round' then true when kind = 'finger_pull' and tl ~ 'square' then false end,
           'pack', case when kind = 'hinge' then coalesce((regexp_match(tl, '(\d+)[ -]?pack'))[1]::int, (regexp_match(tl, 'pack of (\d+)'))[1]::int, 2)
                        else coalesce((regexp_match(tl, '(\d+)[ -]?pack'))[1]::int, (regexp_match(tl, 'pack of (\d+)'))[1]::int, 1) end,
           'name', nullif(btrim(coalesce(p_title, p_mpn, '')), '')));
end $$;

-- hold a product against the order: {result: ok|wrong_colour|not_on_order|cant_tell|already, line_key, why}
create or replace function public.hw_match(p_order integer, p_prod jsonb)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare rows jsonb := public.order_pick_lines(p_order); k text := p_prod->>'kind'; fin text := p_prod->>'finish';
        cand jsonb; fit jsonb; other jsonb; r jsonb; nm text := coalesce(p_prod->>'name', 'This box');
begin
  if k is null then return jsonb_build_object('result', 'cant_tell', 'why', 'Can''t tell what this is from: ' || nm); end if;
  select coalesce(jsonb_agg(x), '[]') into cand from jsonb_array_elements(rows) x
   where x->>'kind' = k and not x ? 'wait'
     and (k <> 'handle' or (
           (p_prod->>'style' is null or lower(x->>'hname') = lower(p_prod->>'style'))
       and (p_prod->'funcs' is null or (p_prod->'funcs') ? (x->>'func'))
       -- a named trim fits only the same trim; a box naming none fits a plain row
       and (case when x->>'trim' is null then p_prod->>'trim' is null else p_prod->>'trim' is null or lower(x->>'trim') = lower(p_prod->>'trim') end)))
     and (k <> 'hinge' or ((p_prod->>'size' is null or x->>'item' like (p_prod->>'size') || '" Hinge%')
                       and (p_prod->>'corner' is null or x->>'item' like '%' || (p_prod->>'corner'))))
     and (k <> 'track' or p_prod->>'length' is null or x->>'item' ~ ((p_prod->>'length') || '"'))
     and (k <> 'finger_pull' or p_prod->>'round' is null or (x->>'item' ~* 'round') = (p_prod->>'round')::boolean);
  if jsonb_array_length(cand) = 0 then
    return jsonb_build_object('result', 'not_on_order', 'why', nm || ' Is Not On This Order. Put It Back.');
  end if;
  if k = 'handle' and (p_prod->>'style' is null or p_prod->'funcs' is null) then
    return jsonb_build_object('result', 'cant_tell', 'why', 'The box does not say the ' || case when p_prod->>'style' is null then 'handle style' else 'function' end || ': ' || nm);
  end if;
  if k = 'handle' and p_prod->>'trim' is null and exists (select 1 from jsonb_array_elements(cand) x where x->>'trim' is not null) then
    return jsonb_build_object('result', 'cant_tell', 'why', 'The box does not say the trim: ' || nm);
  end if;
  -- colour: never assumed
  if exists (select 1 from jsonb_array_elements(cand) x where coalesce(x->>'colour', '') <> '') then
    if fin is null then
      return jsonb_build_object('result', 'cant_tell', 'why', 'The box does not say the finish: ' || nm);
    end if;
    select coalesce(jsonb_agg(x), '[]') into fit from jsonb_array_elements(cand) x where coalesce(x->>'colour', '') in ('', fin);
    if jsonb_array_length(fit) = 0 then
      select x into other from jsonb_array_elements(cand) x limit 1;
      return jsonb_build_object('result', 'wrong_colour', 'why', 'Wrong Colour: ' || nm || ' Is ' || upper(fin) || '. This Order Needs ' || (other->>'colour') || '. Put It Back.');
    end if;
  else fit := cand;
  end if;
  -- the same kind of box can only fit two rows when one box is both (combined Passage/Privacy): take one still needing
  if jsonb_array_length(fit) > 1 and not (k = 'handle' and jsonb_array_length(p_prod->'funcs') > 1) then
    return jsonb_build_object('result', 'cant_tell', 'why', 'Two rows fit ' || nm || ': ' || (select string_agg(x->>'item', ' and ') from jsonb_array_elements(fit) x) || '. Tick it by hand.');
  end if;
  select x into r from jsonb_array_elements(fit) x where (x->>'picked')::int < (x->>'qty')::int order by (x->>'qty')::int - (x->>'picked')::int desc limit 1;
  if r is null then
    select x into r from jsonb_array_elements(fit) x limit 1;
    return jsonb_build_object('result', 'already', 'line_key', r->>'line_key', 'why', 'Already Have All ' || (r->>'qty') || ' ' || (r->>'item') || '. Put It Back.');
  end if;
  return jsonb_build_object('result', 'ok', 'line_key', r->>'line_key', 'row', r);
end $$;

-- tick one matched row: the pack counts its whole box
create or replace function public.hw_tick(p_order integer, p_row jsonb, p_pack integer, p_code text, p_how text, p_result text, p_note text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare need int := (p_row->>'qty')::int; got int := (p_row->>'picked')::int; add int := least(greatest(1, coalesce(p_pack, 1)), need - got); who text := public.hw_me(); sid bigint;
begin
  insert into public.hw_pick_marks (order_id, line_key, qty_picked, by_id, by_name, updated_at)
  values (p_order, p_row->>'line_key', add, auth.uid(), who, now())
  on conflict (order_id, line_key) do update set qty_picked = least(hw_pick_marks.qty_picked + add, need), by_id = auth.uid(), by_name = who, updated_at = now();
  insert into public.hw_pick_scans (order_id, line_key, code, qty, how, result, by_name, note)
  values (p_order, p_row->>'line_key', p_code, add, p_how, p_result, who, p_note) returning id into sid;
  return jsonb_build_object('ok', true, 'result', 'ok', 'auto', p_result <> 'ok', 'scan_id', sid, 'line_key', p_row->>'line_key',
    'item', p_row->>'item', 'colour', p_row->>'colour', 'picked', got + add, 'qty', need, 'added', add, 'doors', p_row->'doors',
    'message', (p_row->>'item') || ' ' || (p_row->>'colour') || ' · ' || (got + add) || ' of ' || need);
end $$;
revoke all on function public.hw_tick(integer, jsonb, integer, text, text, text, text) from public, anon, authenticated;

-- undo one scan's tick (the toast's Undo)
create or replace function public.hw_pick_undo(p_order integer, p_scan bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s record; who text := public.hw_me();
begin
  if not public.can_pick_hardware() then raise exception 'not allowed'; end if;
  select * into s from public.hw_pick_scans where id = p_scan and order_id = p_order and qty > 0 and line_key is not null;
  if not found then raise exception 'Nothing to undo'; end if;
  update public.hw_pick_marks set qty_picked = greatest(0, qty_picked - s.qty), by_id = auth.uid(), by_name = who, updated_at = now()
   where order_id = p_order and line_key = s.line_key;
  update public.hw_pick_scans set qty = 0, result = s.result || '_undone' where id = p_scan;
  insert into public.hw_pick_scans (order_id, line_key, code, qty, how, result, by_name) values (p_order, s.line_key, s.code, -s.qty, 'Undo', 'undo', who);
  return jsonb_build_object('ok', true, 'line_key', s.line_key);
end $$;

-- codes the shop could not use, for an admin to sort out (Andrew 23 Dec:
-- the shop is never asked)
create or replace function public.hw_codes_to_sort()
returns jsonb language sql stable security definer set search_path = public as $$
  select case when exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin' and coalesce(p.active, true)) then (
    select coalesce(jsonb_agg(x order by x->>'last' desc), '[]'::jsonb) from (
      select jsonb_build_object('code', s.code, 'result', (array_agg(s.result order by s.made_at desc))[1],
               'note', (array_agg(s.note order by s.made_at desc))[1], 'times', count(*), 'last', max(s.made_at),
               'orders', (select jsonb_agg(distinct c.order_no) from public.cut_orders c where c.access_order_id = any(array_agg(s.order_id)))) x
        from public.hw_pick_scans s
       where s.result in ('not_found', 'cant_tell', 'unknown') and s.made_at > now() - interval '60 days'
         and not exists (select 1 from public.hw_codes c where c.code = s.code)
       group by s.code) q) else '[]'::jsonb end;
$$;
revoke all on function public.hw_codes_to_sort() from public, anon;
grant execute on function public.hw_codes_to_sort() to authenticated;

-- ---------- 7c. box labels read from a photo (Andrew 23 Dec) ---------
-- Andrew chose "Reader on the device" and asked "maybe it can read a group
-- of labels together as well?". The page reads the printed labels in a
-- photo (Claude reads it, hw-label-read function, section 7d) and sends one entry per label it found:
-- {mpn, text}. Each label goes through the same rules as a scanned box
-- (hw_product, hw_match): nothing is guessed, and a label it can't make
-- sense of comes back unread. One photo is one batch: p_photo is the
-- photo's own fingerprint (SHA-256 from the page), the same photo is never
-- counted twice, and a later photo on the same order is counted only when
-- the picker says these are different boxes (p_again).
create or replace function public.hw_pick_labels(p_order integer, p_labels jsonb, p_photo text, p_again boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare who text := public.hw_me(); pcode text; lab jsonb; a jsonb; b jsonb; prod jsonb; mt jsonb; res jsonb;
        out jsonb := '[]'::jsonb; txt text; mpn text; k text; bad boolean;
begin
  if not public.can_pick_hardware() then raise exception 'not allowed'; end if;
  if coalesce(p_photo, '') !~ '^[0-9a-f]{16,64}$' then raise exception 'photo fingerprint missing'; end if;
  if jsonb_typeof(p_labels) <> 'array' then raise exception 'labels must be a list'; end if;
  pcode := 'L:' || left(p_photo, 40);
  if exists (select 1 from public.hw_pick_scans where order_id = p_order and code = pcode and qty > 0) then
    return jsonb_build_object('ok', false, 'ask', 'same_photo', 'message', 'This Photo Was Already Counted On This Order. Nothing Was Added.');
  end if;
  if not p_again and exists (select 1 from public.hw_pick_scans where order_id = p_order and code like 'L:%' and qty > 0) then
    return jsonb_build_object('ok', false, 'ask', 'earlier_photo', 'message', 'A Label Photo Was Already Counted On This Order. Are These Different Boxes?');
  end if;
  for lab in select x from jsonb_array_elements(p_labels) x limit 60 loop
    mpn := nullif(btrim(lab->>'mpn'), ''); txt := left(coalesce(lab->>'text', ''), 300);
    a := case when mpn is not null then public.hw_product(mpn, null, null) end;
    -- a Schlage label names the style but never says "lever": a style name makes it a handle
    b := case when txt <> '' then public.hw_product(null, txt ||
           case when txt ~* '\m(latitude|dempsey|accent|merano|jazz|longitude|siena|eller|bowery|plymouth|georgian|bell|brookshire|alexandria|andover|whitney|manhattan|northbrook|seville)\M' then ' lever' else '' end, null) end;
    bad := false;
    if a->>'kind' is not null and b->>'kind' is not null then
      foreach k in array array['kind','style','finish','trim'] loop
        if a->>k is not null and b->>k is not null and lower(a->>k) <> lower(b->>k) then bad := true; end if;
      end loop;
      if a->'funcs' is not null and b->'funcs' is not null and a->'funcs' <> b->'funcs' then bad := true; end if;
    end if;
    prod := coalesce(b, '{}'::jsonb) || coalesce(a, '{}'::jsonb);
    prod := prod || jsonb_build_object('name', btrim(coalesce(mpn || ' ', '') || txt));
    if bad then
      mt := jsonb_build_object('result', 'unread', 'why', 'The Item Number And The Words On This Label Disagree. Scan Or Tick It By Hand.');
    elsif prod->>'kind' is null then
      mt := jsonb_build_object('result', 'unread', 'why', 'Could Not Read This Label. Scan Or Tick It By Hand.');
    else
      mt := public.hw_match(p_order, prod);
      if mt->>'result' = 'cant_tell' then mt := mt || jsonb_build_object('result', 'unread'); end if;
    end if;
    if mt->>'result' = 'ok' then
      res := public.hw_tick(p_order, mt->'row', (prod->>'pack')::int, pcode, 'Label Photo', 'label', prod->>'name');
      out := out || jsonb_build_object('result', 'ok', 'item', res->>'item', 'colour', res->>'colour', 'line_key', res->>'line_key',
               'added', res->'added', 'picked', res->'picked', 'qty', res->'qty', 'read', prod->>'name', 'box', lab->'box');
    else
      insert into public.hw_pick_scans (order_id, line_key, code, how, result, by_name, note)
      values (p_order, mt->>'line_key', pcode, 'Label Photo', 'label_' || (mt->>'result'), who, prod->>'name');
      out := out || jsonb_build_object('result', mt->>'result', 'why', mt->>'why', 'read', prod->>'name', 'box', lab->'box');
    end if;
  end loop;
  return jsonb_build_object('ok', true, 'photo', pcode, 'labels', out,
    'counted', (select count(*) from jsonb_array_elements(out) x where x->>'result' = 'ok'));
end $$;
revoke all on function public.hw_pick_labels(integer, jsonb, text, boolean) from public, anon;
grant execute on function public.hw_pick_labels(integer, jsonb, text, boolean) to authenticated;

-- one tap takes back everything one photo ticked
create or replace function public.hw_pick_photo_undo(p_order integer, p_photo text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s record; n int := 0;
begin
  if not public.can_pick_hardware() then raise exception 'not allowed'; end if;
  for s in select id from public.hw_pick_scans where order_id = p_order and code = p_photo and code like 'L:%' and qty > 0 loop
    perform public.hw_pick_undo(p_order, s.id); n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'undone', n);
end $$;
revoke all on function public.hw_pick_photo_undo(integer, text) from public, anon;
grant execute on function public.hw_pick_photo_undo(integer, text) to authenticated;

-- ---------- 7d. labels read by AI (Andrew 23 Dec) --------------------
-- Andrew: "the photo app isn't working ... maybe we should try the ai
-- option?". The label photo now goes to the hw-label-read function, which
-- asks Claude to copy the words on each label. Claude only reads; what a
-- label IS and whether it fits the order is still decided above by
-- hw_pick_labels with the same strict rules. This log keeps a daily limit,
-- what each read cost, and the answer, so the same photo is never paid for
-- twice. Only the function writes here, AS THE CALLER, through these two.
create table if not exists public.hw_label_reads (
  id bigserial primary key,
  made_at timestamptz not null default now(),
  order_id integer,
  photo text not null,
  by_id uuid,
  by_name text,
  status text not null default 'reading',   -- reading, done, failed
  labels jsonb,
  model text,
  in_tokens integer,
  out_tokens integer,
  cost_usd numeric(10,5),
  ms integer,
  error text
);
create index if not exists hw_label_reads_day on public.hw_label_reads (made_at);
create index if not exists hw_label_reads_photo on public.hw_label_reads (photo);
alter table public.hw_label_reads enable row level security;   -- no policies: only the functions below

-- the daily limits, in one place
create or replace function public.hw_label_limits()
returns jsonb language sql immutable as $$ select jsonb_build_object('day_all', 150, 'day_person', 60) $$;

create or replace function public.hw_label_read_start(p_order integer, p_photo text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare lim jsonb := public.hw_label_limits(); n_all int; n_me int; old record; nid bigint;
begin
  if not public.can_pick_hardware() then raise exception 'not allowed'; end if;
  if coalesce(p_photo, '') !~ '^[0-9a-f]{16,64}$' then raise exception 'photo fingerprint missing'; end if;
  -- the same photo read in the last day: give the same answer, pay nothing
  select * into old from public.hw_label_reads
   where photo = p_photo and status = 'done' and made_at > now() - interval '1 day' order by id desc limit 1;
  if found then return jsonb_build_object('ok', true, 'cached', true, 'labels', old.labels, 'id', old.id); end if;
  select count(*), count(*) filter (where by_id = auth.uid()) into n_all, n_me
    from public.hw_label_reads where made_at > date_trunc('day', now() at time zone 'America/Toronto') at time zone 'America/Toronto'
     and status <> 'failed';
  if n_all >= (lim->>'day_all')::int then
    return jsonb_build_object('ok', false, 'message', 'The Label Reader Has Read ' || n_all || ' Photos Today, The Daily Limit. Scan The Boxes Or Tick Them By Hand.');
  end if;
  if n_me >= (lim->>'day_person')::int then
    return jsonb_build_object('ok', false, 'message', 'You Have Read ' || n_me || ' Label Photos Today, The Daily Limit For One Person. Scan The Boxes Or Tick Them By Hand.');
  end if;
  insert into public.hw_label_reads (order_id, photo, by_id, by_name) values (p_order, p_photo, auth.uid(), public.hw_me()) returning id into nid;
  return jsonb_build_object('ok', true, 'cached', false, 'id', nid, 'today', n_all + 1);
end $$;
revoke all on function public.hw_label_read_start(integer, text) from public, anon;
grant execute on function public.hw_label_read_start(integer, text) to authenticated;

create or replace function public.hw_label_read_done(p_id bigint, p_ok boolean, p_labels jsonb, p_model text,
  p_in integer, p_out integer, p_cost numeric, p_ms integer, p_error text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.can_pick_hardware() then raise exception 'not allowed'; end if;
  update public.hw_label_reads set status = case when p_ok then 'done' else 'failed' end, labels = p_labels, model = p_model,
         in_tokens = p_in, out_tokens = p_out, cost_usd = p_cost, ms = p_ms, error = left(p_error, 500)
   where id = p_id and by_id = auth.uid() and status = 'reading';
  return jsonb_build_object('ok', found);
end $$;
revoke all on function public.hw_label_read_done(bigint, boolean, jsonb, text, integer, integer, numeric, integer, text) from public, anon;
grant execute on function public.hw_label_read_done(bigint, boolean, jsonb, text, integer, integer, numeric, integer, text) to authenticated;

-- ---------- 7e. bar codes on hinge items (Andrew 23 Dec) -------------
-- "We need the option to teach hinges, it does not recognize the Onward
-- codes, so let's do this through the inventory tool", then "the add bar
-- code ... is a nightmare. no need for a camera scanner, need a simple
-- button and then a text field to enter the scan and a save button showing
-- it worked", and "add the photo of the hardware item to the displayed
-- box". On Order Supplies, Hardware, every hinge item has Add Barcode: the
-- item already says size, corner and finish, so the code is saved straight
-- into hw_codes in the words the pick rows use (section 4) and Pick Hardware
-- ticks that box by itself. A code already on another item is never moved
-- quietly. The photo is barcodelookup.com's (hw_lookups, copied into
-- hw_codes.photo_url, so it all clears with their data if we ever stop).
-- No stock changes. Matte Black hinges stand in for Aged Bronze, so an
-- Aged Bronze or Black hinge item is the Matte Black pick row.
drop function if exists public.hw_hinge_choices();
drop function if exists public.hw_teach_waiting();
drop function if exists public.hw_hinges_taught();
drop function if exists public.hw_teach_hinge(text, text, text, text, integer);

-- 'size=3.5; corner=5/8 radius; finish=Black' -> {item: '3 1/2" Hinge · 5/8" Radius', colour: 'Matte Black'}
create or replace function public.hw_hinge_of_spec(p_spec text)
returns jsonb language plpgsql immutable as $$
declare sz text; cr text; fin text;
begin
  sz := btrim((regexp_match(coalesce(p_spec, ''), 'size=([^;]+)'))[1]);
  cr := lower(btrim((regexp_match(coalesce(p_spec, ''), 'corner=([^;]+)'))[1]));
  fin := btrim((regexp_match(coalesce(p_spec, ''), 'finish=([^;]+)'))[1]);
  sz := case sz when '3' then '3' when '3.5' then '3 1/2' when '4' then '4' else null end;
  cr := case when cr = 'square' then 'Square' when cr ~ '^1/4' then '1/4" Radius' when cr ~ '^5/8' then '5/8" Radius' else null end;
  fin := case when fin in ('Black', 'Aged Bronze', 'Matte Black') then 'Matte Black' else nullif(fin, '') end;
  if sz is null or cr is null or fin is null then return null; end if;
  return jsonb_build_object('item', sz || '" Hinge · ' || cr, 'colour', fin,
    'key', public.hw_norm_key('hinge|' || sz || '" Hinge · ' || cr || '|' || fin));
end $$;

-- the Add Barcode functions moved to sql/supply-barcodes.sql (every item, 23 Dec)
drop function if exists public.hw_item_codes();
drop function if exists public.hw_item_code_add(uuid, text, integer);
drop function if exists public.hw_item_code_remove(text);

-- ---------- 7f. the jamb sheet of one order (Andrew 24 Dec) ------------
-- "buttons ... so we can open/review all associated drawings for each door.
-- Jamb if applicable, manufacturing drawings, and install drawing." The
-- jamb drawing is the Installer App's (installer/jambs.js), made from the
-- Quotation Utility job linked to the Access order, openings marked Rough
-- Opening. The same openings as install_jamb_sheets_for (sql/installer.sql),
-- keyed by the order instead of an appointment, so Order Details shows it
-- before an install is booked. A change to one should be made to the other.
create or replace function public.order_jamb_sheet(p_order integer)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare no text; r jsonb;
begin
  if not public.can_see_order_detail() then raise exception 'not allowed'; end if;
  select c.order_no into no from cut_orders c where c.access_order_id = p_order limit 1;
  if no is null then
    begin select l.order_no into no from order_list l where l.order_id = p_order limit 1;
    exception when undefined_table or undefined_column then no := null; end;
  end if;
  if no is null then return '[]'::jsonb; end if;
  begin
    select coalesce((select jsonb_agg(jsonb_build_object(
             'n', op->>'number', 'location', op->>'location', 'jamb_w', op->'jambW', 'swing', op->>'swingDir',
             'hinge_match', coalesce((op->>'hingeMatch')::boolean, false), 'existing', op->>'existingType',
             'open_w', op->'openW', 'open_h', op->'openH', 'width', op->'width', 'height', op->'height',
             'door_type', (select o->'v'->>'doorType' from jsonb_array_elements(coalesce(op->'options', '[]'::jsonb)) o where coalesce((o->>'include')::boolean, false) limit 1),
             'product', (select o->'v'->>'productType' from jsonb_array_elements(coalesce(op->'options', '[]'::jsonb)) o where coalesce((o->>'include')::boolean, false) limit 1),
             'contract', (select jsonb_build_object('slab_w', l->'slabW', 'slab_h', l->'slabH', 'width', l->'width', 'height', l->'height',
                                  'style', l->>'doorStyle', 'door_type', l->>'doorType', 'opt', q.data->'portalLines'->>'opt')
                            from jsonb_array_elements(coalesce(q.data->'portalLines'->'lines', '[]'::jsonb)) l
                           where l->>'opening' = op->>'number' limit 1))
           order by e.i)
             from jsonb_array_elements(coalesce(q.data->'openings', '[]'::jsonb)) with ordinality e(op, i)
            where op->>'cond' = 'Rough Opening'), '[]'::jsonb) into r
      from jobs q where q.access_order_no = no
     order by q.updated desc nulls last limit 1;
  exception when undefined_table or undefined_column or invalid_text_representation then r := '[]'::jsonb; end;
  return coalesce(r, '[]'::jsonb);
end $$;
revoke all on function public.order_jamb_sheet(integer) from public, anon;
grant execute on function public.order_jamb_sheet(integer) to authenticated;

-- ---------- 8. picking ------------------------------------------------
create or replace function public.hw_pick_scan(p_order integer, p_code text, p_how text default 'Hand Scanner')
returns jsonb language plpgsql security definer set search_path = public as $$
declare c record; rows jsonb; r jsonb; got int; need int; add int; same jsonb; who text := public.hw_me();
        lk record; prod jsonb; mt jsonb; res jsonb;
begin
  if not public.can_pick_hardware() then raise exception 'not allowed'; end if;
  select * into c from public.hw_codes where code = p_code;
  if not found then
    -- Andrew 23 Dec: no teaching. What barcodelookup.com said decides it.
    select * into lk from public.hw_lookups h
     where p_code ~ '^G:\d{14}$' and lpad(h.code, 14, '0') = substring(p_code from 3) order by h.looked_up_at desc limit 1;
    if not found then
      insert into public.hw_pick_scans (order_id, code, how, result, by_name) values (p_order, p_code, p_how, 'unknown', who);
      return jsonb_build_object('ok', false, 'result', 'unknown', 'message', 'Looking this bar code up…');
    end if;
    if not lk.found then
      insert into public.hw_pick_scans (order_id, code, how, result, by_name) values (p_order, p_code, p_how, 'not_found', who);
      return jsonb_build_object('ok', false, 'result', 'not_found', 'message', 'Barcode Not Found. Tick it by hand; the office will sort the code out.');
    end if;
    prod := public.hw_product(lk.mpn, lk.title, lk.raw->>'color');
    mt := public.hw_match(p_order, prod);
    if mt->>'result' = 'ok' then
      res := public.hw_tick(p_order, mt->'row', (prod->>'pack')::int, p_code, p_how, 'auto', lk.title);
      return res || jsonb_build_object('title', lk.title, 'photo_url', lk.photo_url,
        'message', '✓ ' || (res->>'message') || '. Matched From: ' || coalesce(lk.title, lk.mpn));
    end if;
    insert into public.hw_pick_scans (order_id, line_key, code, how, result, by_name, note)
    values (p_order, mt->>'line_key', p_code, p_how, mt->>'result', who, lk.title);
    return jsonb_build_object('ok', false, 'result', mt->>'result', 'line_key', mt->>'line_key', 'title', lk.title, 'photo_url', lk.photo_url,
      'message', (mt->>'why') || case when coalesce((prod->>'custom')::boolean, false) and mt->>'result' in ('not_on_order', 'wrong_colour')
        then ' If This Is A Schlage Custom Box, The White Label Can Say Another Handle: Read The Label.' else '' end);
  end if;
  rows := public.order_pick_lines(p_order);
  -- a round pull box fills a Round (Back) row too; a row still short comes first
  select x into r from jsonb_array_elements(rows) x
   where x->>'item_key' = c.item_key or regexp_replace(x->>'item_key', ' \((front|back)\)', '') = c.item_key
   order by coalesce((x->>'picked')::int, 0) >= coalesce((x->>'qty')::int, 0), x->>'item_key' = c.item_key desc limit 1;
  if r is null then
    select x into same from jsonb_array_elements(rows) x where x->>'kind' = c.kind and public.hw_norm_key(x->>'item') = public.hw_norm_key(c.item) limit 1;
    insert into public.hw_pick_scans (order_id, code, how, result, by_name) values (p_order, p_code, p_how,
      case when same is not null then 'wrong_colour' else 'not_on_order' end, who);
    if same is not null then
      return jsonb_build_object('ok', false, 'result', 'wrong_colour', 'scanned', c.item || ' ' || c.colour,
        'message', 'Wrong Colour: ' || c.item || ' ' || upper(c.colour) || '. This Order Needs ' || (same->>'colour') || '. Put It Back.');
    end if;
    return jsonb_build_object('ok', false, 'result', 'not_on_order', 'scanned', c.item || ' ' || c.colour,
      'message', c.item || ' ' || c.colour || ' Is Not On This Order. Put It Back.');
  end if;
  if r ? 'wait' then
    return jsonb_build_object('ok', false, 'result', 'wait', 'message', c.item || ': the count is waiting on Andrew. Tick it by hand.');
  end if;
  need := (r->>'qty')::int; got := (r->>'picked')::int;
  if got >= need then
    insert into public.hw_pick_scans (order_id, line_key, code, how, result, by_name) values (p_order, r->>'line_key', p_code, p_how, 'already', who);
    return jsonb_build_object('ok', false, 'result', 'already', 'line_key', r->>'line_key',
      'message', 'Already Have All ' || need || ' ' || (r->>'item') || '. Put It Back.');
  end if;
  add := least(c.pack_qty, need - got);
  insert into public.hw_pick_marks (order_id, line_key, qty_picked, by_id, by_name, updated_at)
  values (p_order, r->>'line_key', add, auth.uid(), who, now())
  on conflict (order_id, line_key) do update set qty_picked = least(hw_pick_marks.qty_picked + add, need),
    by_id = auth.uid(), by_name = who, updated_at = now();
  insert into public.hw_pick_scans (order_id, line_key, code, qty, how, result, by_name) values (p_order, r->>'line_key', p_code, add, p_how, 'ok', who);
  return jsonb_build_object('ok', true, 'result', 'ok', 'line_key', r->>'line_key', 'item', r->>'item', 'colour', r->>'colour',
    'picked', got + add, 'qty', need, 'doors', r->'doors', 'title', c.title, 'photo_url', c.photo_url,
    'message', (r->>'item') || ' ' || (r->>'colour') || ' · ' || (got + add) || ' of ' || need);
end $$;

create or replace function public.hw_pick_set(p_order integer, p_line_key text, p_qty integer, p_short boolean default null, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare who text := public.hw_me(); r jsonb; old int;
begin
  if not public.can_pick_hardware() then raise exception 'not allowed'; end if;
  select x into r from jsonb_array_elements(public.order_pick_lines(p_order)) x where x->>'line_key' = p_line_key;
  if r is null then raise exception 'That row is not on the order'; end if;
  old := (r->>'picked')::int;
  insert into public.hw_pick_marks (order_id, line_key, qty_picked, short, short_note, by_id, by_name, updated_at)
  values (p_order, p_line_key, greatest(0, coalesce(p_qty, old)), coalesce(p_short, false), p_note, auth.uid(), who, now())
  on conflict (order_id, line_key) do update set qty_picked = greatest(0, coalesce(p_qty, hw_pick_marks.qty_picked)),
    short = coalesce(p_short, hw_pick_marks.short), short_note = case when p_short is null then hw_pick_marks.short_note else p_note end,
    by_id = auth.uid(), by_name = who, updated_at = now();
  insert into public.hw_pick_scans (order_id, line_key, qty, how, result, by_name)
  values (p_order, p_line_key, coalesce(p_qty, old) - old, 'By Hand', case when p_short then 'short' else 'hand' end, who);
  return (select x from jsonb_array_elements(public.order_pick_lines(p_order)) x where x->>'line_key' = p_line_key);
end $$;

-- the edge function hw-code-lookup keeps what barcodelookup.com said (service key only)
create or replace function public.hw_lookup_save(p_code text, p_found boolean, p_title text, p_brand text, p_mpn text,
                                                 p_category text, p_photo text, p_raw jsonb)
returns void language sql security definer set search_path = public as $$
  insert into public.hw_lookups (code, found, title, brand, mpn, category, photo_url, raw, looked_up_at)
  values (p_code, p_found, p_title, p_brand, p_mpn, p_category, p_photo, p_raw, now())
  on conflict (code) do update set found = excluded.found, title = excluded.title, brand = excluded.brand, mpn = excluded.mpn,
    category = excluded.category, photo_url = excluded.photo_url, raw = excluded.raw, looked_up_at = now();
$$;

revoke all on function public.order_pick_lines(integer), public.order_detail(integer), public.order_detail_list(text, date),
  public.hw_code_match(text), public.hw_teach(text, text, text, text, text, integer, text, text, text),
  public.hw_pick_scan(integer, text, text), public.hw_pick_set(integer, text, integer, boolean, text),
  public.hw_lookup_save(text, boolean, text, text, text, text, text, jsonb), public.hw_me() from public, anon;
grant execute on function public.order_pick_lines(integer), public.order_detail(integer), public.order_detail_list(text, date),
  public.hw_code_match(text), public.hw_teach(text, text, text, text, text, integer, text, text, text),
  public.hw_pick_scan(integer, text, text), public.hw_pick_set(integer, text, integer, boolean, text), public.hw_me() to authenticated;
revoke all on function public.hw_match(integer, jsonb), public.hw_pick_undo(integer, bigint) from public, anon;
revoke all on function public.hw_match(integer, jsonb) from authenticated;
grant execute on function public.hw_pick_undo(integer, bigint) to authenticated;
grant execute on function public.hw_lookup_save(text, boolean, text, text, text, text, text, jsonb) to service_role;

select 'order page ready' as ok;
