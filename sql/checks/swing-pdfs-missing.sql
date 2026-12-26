-- READ ONLY. Swing door lines on the Cutting orders with and without their Prodim PDF in cut_files (24 Dec).
select c.order_no, c.cut_date, c.folder_found, c.order_status,
       count(*) filter (where (l->>'type_id')::int in (1,2,7,8)) as swing_lines,
       count(*) filter (where (l->>'type_id')::int in (1,2,7,8) and not exists (select 1 from public.cut_files f
           where f.path in (c.access_order_id || '/' || (l->>'opening') || '.pdf', c.access_order_id || '/' || upper(l->>'opening') || '.pdf'))) as swing_no_pdf,
       (select count(*) from public.cut_files f where f.path like c.access_order_id || '/%') as files
from public.cut_orders c, jsonb_array_elements(c.lines) l
group by c.order_no, c.cut_date, c.folder_found, c.order_status, c.access_order_id
having count(*) filter (where (l->>'type_id')::int in (1,2,7,8)) > 0
order by c.cut_date desc limit 60;
