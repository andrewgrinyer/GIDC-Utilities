-- ====================================================================
--  ORIGINAL IN HOME MEASUREMENTS STAY LOCKED (measurement app 2.85)
--  Run this in the Supabase SQL editor. SAFE TO RUN TWICE: it only
--  creates or replaces one function and one trigger. No job is changed
--  by running it.
-- ====================================================================
--
--  Andrew, 3 December 2026: the original in home measurements of a job
--  are locked for good, and every option is worked from them. The app
--  keeps them in jobs.data -> 'orig' and never changes them, but a save
--  from a phone still on an older version, or from a copy opened before
--  the lock, would send the job without them.
--
--  This trigger makes the database keep them: once a job has an original,
--  any save that drops or changes it gets the stored original put back.
--  Everything else in the save goes through as sent.
-- ====================================================================

do $$
begin
  if to_regclass('public.jobs') is null then
    raise exception 'There is no jobs table here. This is the wrong project.';
  end if;
end $$;

create or replace function public.jobs_keep_original()
returns trigger language plpgsql set search_path = public as $$
begin
  if old.data ? 'orig' and jsonb_typeof(old.data -> 'orig') = 'object'
     and (new.data -> 'orig') is distinct from (old.data -> 'orig') then
    new.data := jsonb_set(coalesce(new.data, '{}'::jsonb), '{orig}', old.data -> 'orig', true);
  end if;
  return new;
end $$;

drop trigger if exists jobs_keep_original on public.jobs;
create trigger jobs_keep_original
  before update of data on public.jobs
  for each row execute function public.jobs_keep_original();

comment on function public.jobs_keep_original() is
  'Measurement app 2.85: the original in home measurements (data.orig) never change once saved.';
