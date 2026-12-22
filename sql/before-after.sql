-- ====================================================================
--  BEFORE AND AFTER PICTURES (Quotation Utility 2.99.5)
--  Run this in the Supabase SQL editor. SAFE TO RUN TWICE: it only
--  creates the bucket if it is not there yet. Nothing else changes.
-- ====================================================================
--
--  before-after   a private Storage bucket. The before-after edge function
--                 keeps each job's before photo and AI after pictures here
--                 under <job id>/. Only that function reads or writes it
--                 (with short links), so no policies are needed.
-- ====================================================================

do $$
begin
  if to_regclass('storage.buckets') is not null then
    insert into storage.buckets (id, name, public)
    values ('before-after', 'before-after', false)
    on conflict (id) do nothing;
  else
    raise notice 'No storage schema here (a local test copy): bucket skipped.';
  end if;
end $$;

select 'before-after bucket ready' as what,
       case when exists (select 1 from storage.buckets where id = 'before-after') then 'yes' else 'NO' end as value;
