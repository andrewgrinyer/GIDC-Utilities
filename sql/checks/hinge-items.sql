-- READ ONLY. Hinge stock items and the bar codes the shop scanned that were not recognised.
select json_build_object(
  'items', (select json_agg(json_build_object('id', id, 'name', shop_name, 'spec', spec, 'sup_item', supplier_item, 'pack', pack_qty, 'active', active) order by spec) from public.supply_items where uses = 'hinge'),
  'scans', (select json_agg(x) from (select s.code, s.result, count(*) n, max(s.made_at) last, (select json_build_object('found', l.found, 'title', l.title, 'mpn', l.mpn, 'photo', l.photo_url is not null) from public.hw_lookups l where s.code ~ '^G:' and lpad(l.code, 14, '0') = substring(s.code from 3) limit 1) look
     from public.hw_pick_scans s where s.result in ('unknown','not_found','cant_tell','not_on_order','wrong_colour') and s.code not like 'L:%' group by s.code, s.result) x),
  'codes', (select count(*) from public.hw_codes)) as result;
