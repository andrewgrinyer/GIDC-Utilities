-- Safe to run twice: functions are replaced, the release only touches rows still on hold.
--
-- The job PDF robot (Andrew 25 Dec 2026: "This needs to be a fully automated
-- process. No buttons no salesperson employee person"). A program on SVR-GDDC
-- makes every job PDF itself, past and new, through the job-files edge
-- function. These two lists are for that function only (service role).

-- every job with a fingerprint of its data, so the robot looks again only at jobs that changed
create or replace function public.gidc_jf_robot_jobs()
returns table(id text, h text) language sql stable security definer set search_path = public as $$
  select j.id, md5(j.data::text) from public.jobs j
   where jsonb_typeof(j.data) = 'object'
$$;
revoke all on function public.gidc_jf_robot_jobs() from public, anon, authenticated;
grant execute on function public.gidc_jf_robot_jobs() to service_role;

-- confirmed final measures whose report is not on file yet, in the shape Final Measure reads
create or replace function public.gidc_jf_robot_finals()
returns setof jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', d.id, 'order_ref', d.order_ref, 'customer_addr', d.customer_addr,
           'customer_city', d.customer_city, 'status', d.status::text, 'form', d.form)
    from public.dealer_orders d
   where d.form #>> '{finalMeasure,confirmedAt}' is not null
     and d.form #>> '{fromJob,id}' is not null
     and exists (select 1 from public.jobs j where j.id = d.form #>> '{fromJob,id}')
     and not exists (select 1 from public.job_files f
                      where f.job_id = d.form #>> '{fromJob,id}'
                        and f.key = 'final:' || (d.form #>> '{finalMeasure,confirmedAt}'))
$$;
revoke all on function public.gidc_jf_robot_finals() from public, anon, authenticated;
grant execute on function public.gidc_jf_robot_finals() to service_role;

-- no Release button: the past signed contracts recorded on hold are filed too
update public.job_files set hold = false where hold;

notify pgrst, 'reload schema';
