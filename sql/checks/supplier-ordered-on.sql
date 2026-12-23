-- Read only: how many open Elmira door orders carry the Access Ordered note date, how many
-- show "sold", and every order where the sheet date and the note differ. Safe to run twice (reads only).
select jsonb_build_object(
  'open', count(*),
  'with_note', count(*) filter (where a.ordered_on is not null),
  'shows_sold', count(*) filter (where a.ordered_on is null and o.date_ordered is null),
  'synced_at', max(a.seen_at),
  'differ', coalesce(jsonb_agg(jsonb_build_object('po', a.po, 'sheet', o.date_ordered, 'note', a.ordered_on) order by a.po)
                     filter (where o.date_ordered is not null and a.ordered_on is not null and o.date_ordered <> a.ordered_on), '[]'::jsonb)) as r
  from public.sup_access a left join public.sup_orders o on o.po = a.po and o.kind = a.kind and o.vendor = a.vendor
 where a.kind = 'doors' and a.sent and not a.received;
