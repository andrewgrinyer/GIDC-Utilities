-- READ ONLY. What Read Labels did on real photos today.
select json_agg(x order by x.at) as result from (select s.made_at as at, c.order_no, s.code, s.result, s.note, s.qty
  from public.hw_pick_scans s left join public.cut_orders c on c.access_order_id = s.order_id
 where s.how = 'Label Photo' and s.made_at > now() - interval '1 day') x;
