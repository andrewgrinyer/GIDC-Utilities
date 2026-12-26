-- READ ONLY. The latest AI label reads: status, error, cost, what was read.
select json_agg(x order by x.id desc) as result from (
  select id, made_at, order_id, by_name, status, model, in_tokens, out_tokens, cost_usd, ms, error, labels
    from public.hw_label_reads order by id desc limit 20) x;
