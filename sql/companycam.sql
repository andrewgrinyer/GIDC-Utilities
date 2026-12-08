-- ====================================================================
--  COMPANYCAM LINK, PHASE ONE (measurement app 2.87)
--  Run this in the Supabase SQL editor. SAFE TO RUN TWICE: it only
--  creates things that are not there yet. No job is changed.
-- ====================================================================
--
--  Andrew, 8 December 2026: each measurement job gets a CompanyCam
--  project, and photos taken in the app go into it named with the
--  opening or closet number.
--
--  companycam_projects  one row per job: which CompanyCam project it is.
--                       Only the companycam edge function reads or writes
--                       it (RLS on, no policies), so the app cannot point
--                       a job at somebody else's project.
--  companycam-photos    a private Storage bucket. Each photo sits here
--                       just long enough for CompanyCam to fetch it from a
--                       link that expires in a day; the function clears
--                       anything older than three days.
-- ====================================================================

do $$
begin
  if to_regclass('public.jobs') is null then
    raise exception 'There is no jobs table here. This is the wrong project.';
  end if;
end $$;

create table if not exists public.companycam_projects (
  job_id      text primary key,
  project_id  text not null,
  project_url text,
  how         text,
  made_by     uuid,
  created_at  timestamptz not null default now()
);
alter table public.companycam_projects enable row level security;
revoke all on public.companycam_projects from anon, authenticated;

do $$
begin
  if to_regclass('storage.buckets') is not null then
    insert into storage.buckets (id, name, public)
    values ('companycam-photos', 'companycam-photos', false)
    on conflict (id) do nothing;
  else
    raise notice 'No storage schema here (a local test copy): bucket skipped.';
  end if;
end $$;

notify pgrst, 'reload schema';

-- what is there now
select 'companycam_projects rows' as what, count(*)::text as value from public.companycam_projects
union all
select 'photo bucket ready', case when exists (select 1 from storage.buckets where id = 'companycam-photos') then 'yes' else 'NO' end;
