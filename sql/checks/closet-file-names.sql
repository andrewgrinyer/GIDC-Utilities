-- SAFE TO RUN TWICE. Read only: the closet design PDF names we already know about
-- (Andrew 24 Dec, closet drawing naming rule). Lists the closet PDFs the server has
-- copied up from customer order folders, and the design PDF names uploaded in the
-- Quotation Utility on jobs with closets. Changes nothing.
select jsonb_build_object(
  'server_copies', (select coalesce(jsonb_agg(jsonb_build_object('order', order_id, 'path', path, 'name', name, 'bytes', bytes, 'saved', saved_at) order by order_id, name), '[]'::jsonb)
                      from public.install_closet_files),
  'qu_design_files', (select coalesce(jsonb_agg(x order by x->>'updated' desc), '[]'::jsonb) from (
                        select jsonb_build_object('job', j.id, 'order_no', j.access_order_no, 'closets', j.data->>'closetCount',
                               'design', j.data->'closetFile'->>'name', 'pages', j.data->'closetFile'->>'pages', 'updated', j.updated) x
                          from public.jobs j
                         where j.data->'closetFile' is not null and j.data->'closetFile' <> 'null'::jsonb
                         order by j.updated desc nulls last limit 60) s)
) as closet_names;
