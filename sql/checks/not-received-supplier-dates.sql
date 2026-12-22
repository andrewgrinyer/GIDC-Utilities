-- READ ONLY. Safe to run twice: it only reads. Supplier tracker dates for the
-- "doors not received" report (22 Dec 2026): per Elmira door P.O., the sales
-- orders, shipping update, Ready To Ship, and the latest date entered (with
-- its status). One statement, because the runner shows only the last result.
select coalesce(jsonb_agg(x order by x->>'po'), '[]'::jsonb) from (
  select jsonb_build_object(
    'po', upper(o.po), 'so', o.sales_order, 'kind', o.kind, 'shipping', o.shipping, 'ready_at', o.ready_at,
    'initial_want', o.initial_want, 'date_ordered', o.date_ordered,
    'dates', (select jsonb_agg(jsonb_build_object('v', d.value, 't', d.value_text, 'as', d.entered_as, 'at', d.entered_at::date, 'st', d.status, 'note', d.note) order by d.entered_at)
                from public.sup_dates d where d.sup_order = o.id)) as x
  from public.sup_orders o where not o.hidden and o.kind = 'doors') q;
