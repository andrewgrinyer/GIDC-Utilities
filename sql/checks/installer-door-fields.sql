-- SAFE TO RUN TWICE. Read only (Andrew 24 Dec): what the installer job screen gets per door for
-- tonight's and coming installs: paint colour, door style, product, handle fields, and hardware pick names.
with j as (select distinct access_order_id from install_jobs where day between current_date - 1 and current_date + 7 and access_order_id is not null)
select c.access_order_id, l->>'opening' as opening, l->>'type' as type, l->>'colour' as colour, l->>'style_list' as style_list,
       (select string_agg(coalesce(p->>'style','') || '|' || coalesce(p->>'model',''), ', ') from jsonb_array_elements(coalesce(l->'panels','[]')) p) as panel_styles,
       l->'sheet'->>'product' as product, l->'sheet'->>'handle' as handle, l->'sheet'->>'handle_finish' as finish,
       l->'sheet'->>'frame' as frame, l->'sheet'->>'insert' as insert, coalesce((l->>'gdl')::boolean, false) as gdl,
       (select string_agg(k, ',') from jsonb_object_keys(l) k) as line_keys
  from cut_orders c join j on j.access_order_id = c.access_order_id, jsonb_array_elements(c.lines) l
 order by 1, 2 limit 40;
