-- =====================================================================
-- GIDC · Order Details list: every retail order   (Tools 3.129, 23 Dec 2026)
-- SAFE TO RUN TWICE. Needs sql/cutting.sql and sql/order-page.sql first.
--
-- Andrew, 23 Dec 2026: "the order board needs to have all orders, doors,
-- gdl's and closets...just not show the dealer orders". The list read only
-- cut_orders (the Cutting schedule), so an order showed once Access had a
-- Schedule Cut Date, and GDL only and closet only orders never did.
--
-- order_list is filled by the read only server program
-- powershell/gidc-order-list-sync.ps1 through the order-list-sync edge
-- function: every retail order sold in the last 24 months, open or
-- finished, with what it holds (doors, gdl, closets, garage). A dealer
-- order (Access sale type 4 Deal Doors, or a dealer tag on the last name)
-- arrives as its order id only, dealer = true, and is never listed.
--
-- Hiding dealer orders is for this list only. Cutting, Packing and any
-- hardware already picked are untouched.
-- =====================================================================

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
  insert into order_list (order_id, dealer, order_no, client, address, status, status_id, sold, install, completed, sale_type, kinds, doors, gdl_doors)
  select (o->>'order_id')::int, coalesce((o->>'dealer')::boolean, false),
         case when coalesce((o->>'dealer')::boolean, false) then null else o->>'order_no' end,
         case when coalesce((o->>'dealer')::boolean, false) then null else o->>'client' end,
         case when coalesce((o->>'dealer')::boolean, false) then null else o->>'address' end,
         o->>'status', nullif(o->>'status_id', '')::int,
         nullif(o->>'sold', '')::date, nullif(o->>'install', '')::date, nullif(o->>'completed', '')::date,
         nullif(o->>'sale_type', '')::int,
         coalesce(array(select jsonb_array_elements_text(case when jsonb_typeof(o->'kinds') = 'array' then o->'kinds' else '[]'::jsonb end)), '{}'),
         coalesce(nullif(o->>'doors', '')::int, 0), coalesce(nullif(o->>'gdl_doors', '')::int, 0)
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
    'job', j, 'portal', null, 'doors', '[]'::jsonb, 'picks', '[]'::jsonb, 'pick_notes', '[]'::jsonb, 'trims', '[]'::jsonb);
end $$;
revoke all on function public.order_detail_lite(integer) from public, anon;
grant execute on function public.order_detail_lite(integer) to authenticated;

select 'order list ready' as result;
