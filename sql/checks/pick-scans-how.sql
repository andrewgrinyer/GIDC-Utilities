-- READ ONLY. How the shop has scanned on Pick Hardware (camera or hand scanner), and results.
select json_agg(x) as result from (select how, result, count(*) as n, max(at) as last from public.hw_pick_scans group by how, result order by max(at) desc) x;
