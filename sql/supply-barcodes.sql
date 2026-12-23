-- =====================================================================
--  GIDC · Bar codes on every materials item (Tools 3.136, 23 Dec 2026)
--
--  SAFE TO RUN TWICE. The table is "create table if not exists", functions
--  "create or replace", the policy is dropped and made again. Nothing is
--  deleted. Run after sql/supplies.sql, sql/sanding-role.sql and
--  sql/order-page.sql (hw_codes, hw_teach, hw_hinge_of_spec).
--
--  Andrew 23 Dec: "All items in materials need to have the option to scan
--  them in". Every item on every Order Supplies list gets Add Barcode (one
--  text box, Enter or Save, a green Saved) and the product photo from
--  barcodelookup.com when they have one. A code belongs to one item and is
--  never moved quietly. An item that is also a Pick Hardware row (hinges,
--  tracks, rollers, floor guides, finger pulls, flush bolts, mag catches,
--  bifold knobs) is saved into hw_codes too, so Pick Hardware ticks that
--  box by itself. The photo and name are barcodelookup's (copied from
--  hw_lookups, cleared with their data if we ever stop). No stock changes.
-- =====================================================================

create table if not exists public.supply_codes (
  code        text primary key,               -- 'G:' + 14 digits (hwscan/scan-core.js keyOf)
  digits      text not null,
  item_id     uuid not null references public.supply_items(id) on delete cascade,
  pack_qty    numeric(9,2) not null default 1 check (pack_qty > 0 and pack_qty < 100000),
  title       text,
  photo_url   text,
  by_id       uuid default auth.uid(),
  by_name     text,
  made_at     timestamptz not null default now()
);
create index if not exists supply_codes_item on public.supply_codes (item_id);
alter table public.supply_codes enable row level security;
drop policy if exists supply_codes_read on public.supply_codes;
create policy supply_codes_read on public.supply_codes for select to authenticated
  using (exists (select 1 from public.supply_items i where i.id = item_id and public.can_use_supply_list(i.category)));
revoke all on public.supply_codes from anon;
revoke insert, update, delete on public.supply_codes from authenticated;
grant select on public.supply_codes to authenticated;

-- the Pick Hardware row a materials item is, in the words of order_pick_lines
create or replace function public.supply_pick_of(p_item uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare i record; fin text; L text; nm text;
begin
  select * into i from public.supply_items where id = p_item;
  if not found or i.category <> 'hardware' then return null; end if;
  nm := lower(coalesce(i.shop_name, ''));
  fin := btrim((regexp_match(coalesce(i.spec, ''), 'finish=([^;]+)'))[1]);
  fin := case when fin = 'Black' then 'Matte Black' else nullif(fin, '') end;
  if i.uses = 'hinge' then
    return (select jsonb_build_object('kind', 'hinge', 'item', h->>'item', 'colour', h->>'colour') from public.hw_hinge_of_spec(i.spec) h where h is not null);
  elsif i.uses = 'track' then
    L := btrim((regexp_match(coalesce(i.spec, ''), 'length=([0-9]+)'))[1]);
    if L is null then return null; end if;
    return jsonb_build_object('kind', 'track', 'item', 'Bypass Track ' || L || '"', 'colour', '');
  elsif i.uses = 'roller_set' then return jsonb_build_object('kind', 'roller', 'item', 'Extra Roller Set', 'colour', '');
  elsif i.uses = 'floor_guide' then return jsonb_build_object('kind', 'floor_guide', 'item', 'Floor Guide', 'colour', '');
  elsif i.uses = 'finger_pull' and fin is not null then
    return jsonb_build_object('kind', 'finger_pull', 'colour', fin, 'item',
      case when coalesce(i.spec, '') ~* 'shape=square' then 'Finger Pull Square (Front)' else 'Finger Pull Round' end);
  elsif i.uses = 'flush_bolt' and fin is not null then
    return jsonb_build_object('kind', 'flush_bolt', 'item', 'Flush Bolt · 6" Radius Bottom', 'colour', fin);
  elsif nm ~ 'mag(netic)? catch' then return jsonb_build_object('kind', 'mag_catch', 'item', 'Mag Catch', 'colour', '');
  elsif nm ~ 'premium bifold track' then return jsonb_build_object('kind', 'track', 'item', 'Premium Bifold Track', 'colour', '');
  elsif nm ~ 'bifold track' then return jsonb_build_object('kind', 'track', 'item', 'Bifold Track', 'colour', '');
  elsif nm ~ 'barn' and nm ~ 'track' then return jsonb_build_object('kind', 'track', 'item', 'Barn Door Track', 'colour', '');
  elsif nm ~ 'bifold knob' and fin is not null then return jsonb_build_object('kind', 'bifold_knob', 'item', 'Bifold Knob', 'colour', fin);
  end if;
  return null;
end $$;

-- every item on one list with its bar codes and photo
create or replace function public.supply_codes_list(p_category text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.can_use_supply_list(p_category) then return null; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('item_id', i.id, 'pick', public.supply_pick_of(i.id) is not null,
            'pack', coalesce(nullif(i.order_step, 0), case when i.uses = 'hinge' then 2 else 1 end),
            'codes', coalesce((select jsonb_agg(jsonb_build_object('code', c.code, 'digits', c.digits, 'pack', c.pack_qty,
                       'title', c.title, 'photo_url', c.photo_url, 'by', c.by_name) order by c.made_at)
                       from public.supply_codes c where c.item_id = i.id), '[]'::jsonb))), '[]'::jsonb)
            from public.supply_items i where i.category = p_category);
end $$;
revoke all on function public.supply_codes_list(text) from public, anon;
grant execute on function public.supply_codes_list(text) to authenticated;

create or replace function public.supply_code_add(p_item uuid, p_scan text, p_pack numeric default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare i record; d text; k text; old record; oth record; lk record; pk jsonb; pack numeric;
begin
  select * into i from public.supply_items where id = p_item;
  if not found then raise exception 'no such item'; end if;
  if not public.can_use_supply_list(i.category) then raise exception 'not allowed'; end if;
  d := regexp_replace(coalesce(p_scan, ''), '\D', '', 'g');
  if length(d) not in (8, 12, 13, 14) then
    return jsonb_build_object('ok', false, 'message', 'That is not a box bar code (' || left(btrim(coalesce(p_scan, '')), 30) || '). Scan the bar code with the long number under it.');
  end if;
  k := 'G:' || lpad(d, 14, '0');
  select c.*, s.shop_name, s.category into old from public.supply_codes c join public.supply_items s on s.id = c.item_id where c.code = k;
  if found and old.item_id <> p_item then
    return jsonb_build_object('ok', false, 'message', 'Bar Code ' || d || ' Is Already On ' || old.shop_name || '. Remove It There First If That Is Wrong.');
  end if;
  if found then return jsonb_build_object('ok', true, 'already', true, 'digits', d, 'message', 'Already Saved On This Item.'); end if;
  pk := public.supply_pick_of(p_item);
  select * into oth from public.hw_codes h where h.code = k;
  if found and (pk is null or oth.item_key <> public.hw_norm_key(oth.kind || '|' || (pk->>'item') || '|' || (pk->>'colour'))) then
    return jsonb_build_object('ok', false, 'message', 'Bar Code ' || d || ' Is Already Known On Pick Hardware As ' || oth.item || ' ' || oth.colour || '. Remove It There First If That Is Wrong.');
  end if;
  pack := coalesce(nullif(p_pack, 0), nullif(i.order_step, 0), case when i.uses = 'hinge' then 2 else 1 end);
  select * into lk from public.hw_lookups x where lpad(x.code, 14, '0') = lpad(d, 14, '0') and x.found order by x.looked_up_at desc limit 1;
  insert into public.supply_codes (code, digits, item_id, pack_qty, title, photo_url, by_id, by_name)
  values (k, d, p_item, pack, lk.title, lk.photo_url, auth.uid(), public.hw_me());
  if pk is not null then
    perform public.hw_teach(k, d, pk->>'kind', pk->>'item', pk->>'colour', greatest(1, least(500, round(pack)::int)), lk.title, lk.photo_url, 'taught');
  end if;
  return jsonb_build_object('ok', true, 'digits', d, 'pack', pack, 'pick', pk is not null, 'title', lk.title, 'photo_url', lk.photo_url, 'message', 'Saved.');
end $$;
revoke all on function public.supply_code_add(uuid, text, numeric) from public, anon;
grant execute on function public.supply_code_add(uuid, text, numeric) to authenticated;

create or replace function public.supply_code_remove(p_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare c record;
begin
  select s.* into c from public.supply_codes s where s.code = p_code;
  if not found then return jsonb_build_object('ok', false); end if;
  if not exists (select 1 from public.supply_items i where i.id = c.item_id and public.can_use_supply_list(i.category)) then raise exception 'not allowed'; end if;
  delete from public.supply_codes where code = p_code;
  delete from public.hw_codes where code = p_code and source = 'taught';
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.supply_code_remove(text) from public, anon;
grant execute on function public.supply_code_remove(text) to authenticated;

-- codes saved from the hinge cards in Tools 3.135 (only in hw_codes) join their item once
insert into public.supply_codes (code, digits, item_id, pack_qty, title, photo_url, by_id, by_name, made_at)
select h.code, coalesce(nullif(regexp_replace(coalesce(h.raw, ''), '\D', '', 'g'), ''), ltrim(substr(h.code, 3), '0')), i.id, h.pack_qty, h.title, h.photo_url, h.taught_by, h.taught_name, h.taught_at
from public.supply_items i
cross join lateral (select public.supply_pick_of(i.id) pk) p
join public.hw_codes h on h.source = 'taught' and h.code like 'G:%'
  and h.item_key = public.hw_norm_key(h.kind || '|' || (p.pk->>'item') || '|' || (p.pk->>'colour'))
where i.category = 'hardware' and i.uses = 'hinge' and p.pk is not null
order by coalesce(i.spec, '') ~ 'Aged Bronze'   -- a Matte Black code goes on the Black hinge, not Aged Bronze
on conflict (code) do nothing;
