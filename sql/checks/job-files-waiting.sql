-- Read only. Safe to run twice. Signed contracts waiting for Access to show the estimate sold.
select jsonb_agg(x) from (
  select j.access_estimate_id as estimate, j.data->>'customer' as customer, j.data->>'address' as address,
         coalesce(j.data->>'salesRep', j.data->>'owner') as rep, j.data#>>'{signed,at}' as signed_at, j.data#>>'{signed,name}' as signed_by,
         a.order_no, a.sold_on, a.first_name, a.last_name, f.tries, left(f.last_error, 120) as error
    from public.job_files f join public.jobs j on j.id = f.job_id
    left join public.access_customers a on a.estimate_id = j.access_estimate_id
   where f.kind = 'contract' and f.filed_at is null) x;
