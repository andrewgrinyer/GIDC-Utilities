-- SAFE TO RUN TWICE. Read only: is the installer sync landing, and which sign ins match the invited names.
select (select count(*) from install_jobs) as jobs, (select max(pulled_at) from install_jobs) as pulled_at,
       (select jsonb_agg(jsonb_build_object('truck', truck, 'unit', titan_unit) order by sort) from install_trucks) as trucks,
       (select jsonb_agg(distinct x) from (select trim(unnest(string_to_array(team, ','))) x from install_jobs) t) as invited_names,
       (select jsonb_agg(jsonb_build_object('name', p.name, 'role', p.role,
                 'invited_today', (select count(*) from install_jobs j where j.day = current_date and install_invited(j.team, p.name))))
          from profiles p where p.role in ('installer') or exists (select 1 from install_jobs j where install_invited(j.team, p.name))) as sign_ins,
       (select jsonb_agg(p.name) from profiles p where p.name ilike 'sanchita%') as sanchita,
       (select count(*) from install_closet_files) as closet_files;
