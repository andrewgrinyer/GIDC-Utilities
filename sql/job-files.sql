-- Safe to run twice: every statement checks or replaces what is already there.
--
-- Job PDFs saved into the customer folders on the server (Andrew 25 Dec 2026).
--
--   Customer Quotation folder:  Initial Measurement, every estimate revision
--   Customer Sold Orders folder: signed contract, change orders, Final
--                                Measurement Report, signed closet design
--   Only the newest copy of each document stays in the main folder; the
--   older one moves into that folder's Archive (nothing is ever deleted).
--   Jobs not linked to Access go into "<year>\<M Month>\Not Linked" under
--   Customer Quotations, in the month of the job's date.
--
-- How it flows
--   1. The Quotation Utility and Final Measure make the PDF in the browser
--      (the same code that makes the estimate and contract today), put it in
--      the private storage bucket job-files and record it here with
--      gidc_job_file_add().
--   2. Contracts signed by email are already stored by remote-sign in
--      signed-contracts; the trigger below records them, so they are filed even
--      when nobody has the app open.
--   3. The server (gidc-job-files.ps1, every minute in GIDC live) asks the
--      job-files edge function for what is waiting, finds the folder in Access
--      and on disk, files it, moves the older copy to Archive and reports back.
--   Past jobs (Andrew 25 Dec: "go back and do this for all orders") are
--   recorded with hold = true and wait until an administrator releases them
--   (gidc_job_files_release), after Andrew has seen the counts.

-- ---- who may record a job PDF ---------------------------------------------
-- An allowlist (CONTEXT.md section 3): administrators, office staff, sales,
-- and anybody with the Measure Tech tick. A cut off login gets nothing.
do $$
declare act text := '';
begin
  if exists (select 1 from information_schema.columns where table_schema = 'public'
              and table_name = 'profiles' and column_name = 'active') then
    act := 'and coalesce(p.active, true)';
  end if;
  execute format($f$
    create or replace function public.can_file_job_pdfs()
    returns boolean language sql stable security definer set search_path = public as $b$
      select exists (select 1 from public.profiles p
                      where p.id = auth.uid() %s
                        and (p.role in ('admin', 'user', 'sales') or coalesce(p.measure_tech, false)))
    $b$ $f$, act);
end $$;
revoke all on function public.can_file_job_pdfs() from public, anon;
grant execute on function public.can_file_job_pdfs() to authenticated;

-- ---- the record --------------------------------------------------------------
create table if not exists public.job_files (
  id          uuid primary key default gen_random_uuid(),
  job_id      text not null,
  key         text not null,            -- one per document: initial, estimate:A:3, contract:<signed at>, closet:<signed at>, final:<confirmed at>
  kind        text not null,            -- initial | estimate | contract | closet | final
  grp         text not null,            -- documents that replace each other: initial, estimate:A, contract, closet, final
  folder      text not null,            -- quote | order
  title       text not null,            -- "Estimate Option A Rev 3", "Change Order 001"
  bucket      text not null default 'job-files',
  path        text not null,            -- in the bucket
  made_at     timestamptz not null default now(),
  doc_at      timestamptz,              -- when the step happened (for ordering)
  made_by     uuid default auth.uid(),
  made_by_name text,
  hold        boolean not null default false,
  filed_at    timestamptz,
  filed_path  text,                     -- where the server put it
  archived_at timestamptz,
  archived_path text,                   -- where it went when a newer one replaced it
  tries       integer not null default 0,
  last_error  text,
  error_at    timestamptz,
  meta        jsonb not null default '{}'::jsonb,
  unique (job_id, key)
);
create index if not exists job_files_waiting on public.job_files (made_at) where filed_at is null and not hold;
alter table public.job_files enable row level security;
revoke all on public.job_files from anon, authenticated;
grant select on public.job_files to authenticated;
drop policy if exists job_files_read on public.job_files;
create policy job_files_read on public.job_files for select to authenticated
  using (public.can_file_job_pdfs());

comment on table public.job_files is
  'Job PDFs waiting for, or filed into, the customer folders on SVR-GDDC (Andrew 25 Dec 2026). Written only by gidc_job_file_add, the signed contract trigger and the job-files edge function.';

-- ---- the bucket ------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('job-files', 'job-files', false)
on conflict (id) do nothing;

drop policy if exists job_files_store_add on storage.objects;
create policy job_files_store_add on storage.objects for insert to authenticated
  with check (bucket_id = 'job-files' and public.can_file_job_pdfs());
drop policy if exists job_files_store_read on storage.objects;
create policy job_files_store_read on storage.objects for select to authenticated
  using (bucket_id = 'job-files' and public.can_file_job_pdfs());

-- ---- recording a PDF ---------------------------------------------------------
-- The app has already put the PDF in the bucket at p_path. A key already
-- recorded is left exactly as it is (the first copy wins), so two devices
-- making the same estimate file it once. p_backfill (administrators only)
-- records a past job's PDF on hold.
create or replace function public.gidc_job_file_add(
  p_job text, p_key text, p_kind text, p_grp text, p_folder text, p_title text,
  p_path text, p_doc_at timestamptz default null, p_meta jsonb default '{}'::jsonb,
  p_backfill boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare me text; row public.job_files;
begin
  if not public.can_file_job_pdfs() then raise exception 'Not allowed to file job PDFs'; end if;
  if p_backfill and not public.is_admin() then raise exception 'Only an administrator files past jobs'; end if;
  if not exists (select 1 from public.jobs where id = p_job) then raise exception 'No such job'; end if;
  if p_kind not in ('initial', 'estimate', 'contract', 'closet', 'final') then raise exception 'Unknown kind %', p_kind; end if;
  if p_folder not in ('quote', 'order') then raise exception 'Unknown folder %', p_folder; end if;
  if coalesce(p_path, '') !~ ('^' || p_job || '/') then raise exception 'The PDF must be stored under the job'; end if;
  select coalesce(nullif(trim(name), ''), email) into me from public.profiles where id = auth.uid();
  insert into public.job_files (job_id, key, kind, grp, folder, title, path, doc_at, meta, made_by_name, hold)
  values (p_job, p_key, p_kind, p_grp, p_folder, left(p_title, 120), p_path, p_doc_at, coalesce(p_meta, '{}'::jsonb), me, p_backfill)
  on conflict (job_id, key) do nothing
  returning * into row;
  return jsonb_build_object('ok', true, 'new', row.id is not null);
end $$;
revoke all on function public.gidc_job_file_add(text, text, text, text, text, text, text, timestamptz, jsonb, boolean) from public, anon;
grant execute on function public.gidc_job_file_add(text, text, text, text, text, text, text, timestamptz, jsonb, boolean) to authenticated;

-- the keys a job already has, so the app does not make a PDF twice
create or replace function public.gidc_job_file_keys(p_job text)
returns setof text language sql stable security definer set search_path = public as $$
  select key from public.job_files where job_id = p_job and public.can_file_job_pdfs()
$$;
revoke all on function public.gidc_job_file_keys(text) from public, anon;
grant execute on function public.gidc_job_file_keys(text) to authenticated;

-- ---- contracts signed by email ------------------------------------------------
-- a time the app wrote, ISO text or (older test data) milliseconds; null if neither
create or replace function public.gidc_jf_ts(p text)
returns timestamptz language plpgsql immutable as $$
begin
  if p is null or p = '' then return null; end if;
  if p ~ '^\d{11,14}$' then return to_timestamp(p::bigint / 1000.0); end if;
  return p::timestamptz;
exception when others then return null;
end $$;
-- remote-sign stores the signed PDF in signed-contracts and writes
-- data.signed.path; the contracts it replaced keep their path in data.contracts.
create or replace function public.gidc_job_files_from_signed(p_job text, p_data jsonb, p_hold boolean)
returns void language plpgsql security definer set search_path = public as $$
declare s jsonb; c jsonb;
begin
  s := p_data->'signed';
  if s ? 'path' and coalesce(s->>'path', '') <> '' and coalesce(s->>'at', '') <> '' then
    insert into public.job_files (job_id, key, kind, grp, folder, title, bucket, path, doc_at, meta, made_by_name, hold)
    values (p_job, 'contract:' || (s->>'at'), 'contract', 'contract', 'order',
            case when coalesce(nullif(regexp_replace(coalesce(s->>'rev', ''), '\D', '', 'g'), '')::int, 0) > 0 then 'Change Order ' || lpad(regexp_replace(s->>'rev', '\D', '', 'g'), 3, '0') else 'Signed Contract' end,
            'signed-contracts', s->>'path', public.gidc_jf_ts(s->>'at'),
            jsonb_build_object('rev', s->'rev', 'where', 'remote', 'name', s->>'name'), 'Signed by email', p_hold)
    on conflict (job_id, key) do nothing;
  end if;
  for c in select * from jsonb_array_elements(coalesce(p_data->'contracts', '[]'::jsonb)) loop
    if coalesce(c->>'path', '') <> '' and coalesce(c->>'at', '') <> '' then
      insert into public.job_files (job_id, key, kind, grp, folder, title, bucket, path, doc_at, meta, made_by_name, hold)
      values (p_job, 'contract:' || (c->>'at'), 'contract', 'contract', 'order',
              case when coalesce(nullif(regexp_replace(coalesce(c->>'rev', ''), '\D', '', 'g'), '')::int, 0) > 0 then 'Change Order ' || lpad(regexp_replace(c->>'rev', '\D', '', 'g'), 3, '0') else 'Signed Contract' end,
              'signed-contracts', c->>'path', public.gidc_jf_ts(c->>'at'),
              jsonb_build_object('rev', c->'rev', 'where', c->>'where', 'name', c->>'name'), 'Signed contract on file', p_hold)
      on conflict (job_id, key) do nothing;
    end if;
  end loop;
end $$;
revoke all on function public.gidc_job_files_from_signed(text, jsonb, boolean) from public, anon, authenticated;

create or replace function public.jobs_job_files_trg()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if coalesce(new.data->'signed'->>'path', '') <> ''
     and (tg_op = 'INSERT' or (new.data->'signed'->>'path') is distinct from (old.data->'signed'->>'path')) then
    perform public.gidc_job_files_from_signed(new.id, new.data, false);
  end if;
  return new;
exception when others then
  return new;          -- filing must never stop a job from saving
end $$;
drop trigger if exists jobs_job_files on public.jobs;
create trigger jobs_job_files after insert or update of data on public.jobs
  for each row execute function public.jobs_job_files_trg();

-- past jobs signed by email, on hold until released
do $$
declare r record;
begin
  for r in select id, data from public.jobs
            where coalesce(data->'signed'->>'path', '') <> '' or jsonb_array_length(coalesce(data->'contracts', '[]'::jsonb)) > 0 loop
    begin
      perform public.gidc_job_files_from_signed(r.id, r.data, true);
    exception when others then raise notice 'job % not recorded: %', r.id, sqlerrm;
    end;
  end loop;
end $$;

-- ---- counts and release (administrators) -----------------------------------------
create or replace function public.gidc_job_files_status()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Administrators only'; end if;
  return jsonb_build_object(
    'jobs',        (select count(*) from public.jobs),
    'linked',      (select count(*) from public.jobs where access_estimate_id is not null),
    'not_linked',  (select count(*) from public.jobs where access_estimate_id is null),
    'on_hold',     (select count(*) from public.job_files where hold),
    'on_hold_jobs',(select count(distinct job_id) from public.job_files where hold),
    'waiting',     (select count(*) from public.job_files where not hold and filed_at is null),
    'filed',       (select count(*) from public.job_files where filed_at is not null),
    'failing',     (select count(*) from public.job_files where filed_at is null and last_error is not null),
    'by_kind',     (select jsonb_object_agg(kind, n) from (select kind, count(*) n from public.job_files group by kind) t),
    'errors',      (select jsonb_agg(jsonb_build_object('job', job_id, 'title', title, 'error', last_error, 'at', error_at) order by error_at desc)
                      from (select * from public.job_files where filed_at is null and last_error is not null order by error_at desc limit 20) e));
end $$;
revoke all on function public.gidc_job_files_status() from public, anon;
grant execute on function public.gidc_job_files_status() to authenticated;

create or replace function public.gidc_job_files_release()
returns integer language plpgsql security definer set search_path = public as $$
declare n integer;
begin
  if not public.is_admin() then raise exception 'Administrators only'; end if;
  update public.job_files set hold = false where hold;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.gidc_job_files_release() from public, anon;
grant execute on function public.gidc_job_files_release() to authenticated;

notify pgrst, 'reload schema';
