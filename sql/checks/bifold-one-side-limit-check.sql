-- Read only check, safe to run twice: changes nothing. Andrew 23 Dec moved the bifold one side
-- cut limit from 1" to 3/4" per pair (2" to 1 1/2" on a double). Lists every bifold on the
-- Cutting screen whose drawing changes (off over the new limit, up to the old one), and every
-- bifold that loses more than 3/8" from each side even when both sides are cut, with how many
-- of its doors are scanned cut and how many of its stickers were printed.
with b as (
  select o.access_order_id, o.order_no, o.client, o.cut_date, l,
         greatest(coalesce((l->>'qty')::numeric, 1), 1) as q,
         greatest(0, (l->>'order_w')::numeric * greatest(coalesce((l->>'qty')::numeric, 1), 1) - (l->>'open_w')::numeric) as off
    from public.cut_orders o, jsonb_array_elements(o.lines) l
   where (l->>'type_id')::int in (3, 11) and (l->>'open_w') is not null and (l->>'order_w') is not null
)
select b.access_order_id, b.order_no, b.client, b.cut_date, b.l->>'opening' as opening, b.l->>'type' as type,
       b.q as qty, (b.l->>'order_w')::numeric as order_w, (b.l->>'open_w')::numeric as open_w, b.off,
       case when b.off > b.q * 0.75 and b.off <= b.q * 1 then 'CHANGES: was one side, now both sides' else '' end as change,
       case when b.off / (b.q * 4) > 0.375 then 'over 3/8 each side' else '' end as heavy,
       b.l->>'status' as access_status,
       (select count(*) from public.cut_scans s where s.door_order_id = (b.l->>'id')::int and s.kind = 'door' and s.state not in ('undo', 'undone')) as doors_scanned,
       (select count(*) from public.cut_sticker_prints p, jsonb_array_elements(b.l->'panels') pn
         where p.access_order_id = b.access_order_id and p.code = pn->>'id') as stickers_printed
  from b
 where (b.off > b.q * 0.75 and b.off <= b.q * 1) or b.off / (b.q * 4) > 0.375
 order by b.cut_date desc, b.order_no, opening;
