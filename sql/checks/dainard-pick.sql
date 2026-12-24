-- READ ONLY check. SAFE TO RUN TWICE (changes nothing).
-- Andrew 23 Dec 2026: the Dainard order he is picking (Access order 5219), its pick rows and marks.
select set_config('request.jwt.claim.sub', (select id::text from public.profiles where lower(email) = 'andrew@grinyer.ca'), false);
select json_build_object('order', (select json_build_object('no', order_no, 'client', client) from public.cut_orders where access_order_id = 5219),
  'picks', public.order_pick_lines(5219),
  'lines', (select json_agg(json_build_object('o', l->>'opening', 't', l->>'type', 'ht', l->>'handle_type', 'h', l->'sheet'->>'handle', 'hs', l->'sheet'->>'handle_style', 'f', l->'sheet'->>'handle_finish', 'tr', l->'sheet'->>'trim_style'))
              from public.cut_orders c, jsonb_array_elements(c.lines) l where c.access_order_id = 5219))::text as out;
