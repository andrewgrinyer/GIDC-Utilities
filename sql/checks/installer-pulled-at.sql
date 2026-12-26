-- read only, safe to run twice
select max(pulled_at) as installer_pulled_at, now() from public.install_jobs;
