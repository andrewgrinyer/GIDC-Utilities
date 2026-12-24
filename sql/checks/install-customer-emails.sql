-- SAFE TO RUN TWICE. Read only: every On Our Way customer email the installer app has tried (Andrew 23 Dec check).
select e.at, e.day, j.client, j.order_no, e.who_name as installer, e.detail->>'emailed_to' as emailed_to_masked,
       e.emailed_at is not null as sent, t.emailed_to is not null as tracking_had_email
  from install_events e left join install_jobs j on j.appt_id = e.appt_id
  left join install_tracking t on t.appt_id = e.appt_id
 where e.kind = 'on_way' order by e.at;
