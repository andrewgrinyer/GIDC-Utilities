-- SAFE TO RUN TWICE. Read only (Andrew 24 Dec): hardware pick row names for coming installs, to find supplier names.
with j as (select distinct access_order_id from install_jobs where day between current_date - 1 and current_date + 7 and access_order_id is not null)
select j.access_order_id, x->>'kind' as kind, x->>'item' as item, x->>'colour' as colour
  from j, jsonb_array_elements(public.order_pick_lines(j.access_order_id)) x limit 60;
