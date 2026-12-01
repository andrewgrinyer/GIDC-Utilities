-- ====================================================================
--  GRINYER ENVIRONMENTAL: documents and safety forms
--  Run this in the Supabase SQL editor. Safe to run twice, and safe in
--  any order with the other files in sql/. It only adds: nothing that
--  exists is changed or dropped, and nothing kept here is ever deleted
--  by running it again.
-- ====================================================================
--
--  Andrew, 1 December 2026: a third section on the tools site for
--  Grinyer Environmental (stormwater services), branded in its blues,
--  open to three people only: Andrew Grinyer, Ashley Grinyer and Kevin
--  Good. Inside it:
--    a document library with two folders, CB Shield and Hydroguard,
--      where documents can be added, viewed and downloaded
--    the Daily Hazard Assessment (GE DHA 001 / 002) and the Confined
--      Space Entry Permit (GE CSP 001 / 002), filled on a phone; each
--      submitted form is kept here with the photo of it
--    entrant and attendant drop downs: Andrew Grinyer, Kevin Good,
--      Scott Astley, Larry Ferriman, with Add new (Andrew, 1 December);
--      the same list for the DHA supervisor, with their phone numbers
--    each employee's training certificates (WHMIS, Working at Heights,
--      Confined Space, Four or Five Step) with Share my training, which
--      emails a PDF of them to an address typed in (Andrew, 1 December)
--
--  WHO MAY
--    can_use_ge()   true only for a login listed in ge_access. A list of
--                   who may, so every role, every dealer and anybody
--                   added to the company later gets nothing here until
--                   somebody adds them to the list on purpose.
--    ge_access is filled below from profiles, by whole name. A name that
--    has no login yet is skipped and listed in the result at the end;
--    make that login, then run this file again. Nobody signed in can
--    change ge_access: only this SQL editor can.
--
--  THE FORMS ARE A RECORD (Ontario confined space records)
--    A submitted form cannot be changed or deleted, by anybody, the
--    service role included: a trigger refuses it. The time it was
--    submitted and who submitted it are set by the database, not the
--    phone. The photo goes into the ge-form-photos bucket at
--    yyyy/mm/<id>.png, where it can be added but never replaced or
--    removed. Kept with no end date, which covers the one year minimum.
--
--  If email-verification.sql runs after this file, run this file once
--  more so the helper picks up its email rule as well.
-- ====================================================================

do $$
begin
  if to_regclass('public.profiles') is null then
    raise exception 'profiles is not here. This is the wrong project.';
  end if;
end $$;

-- ---------- 1. who may ------------------------------------------------
create table if not exists public.ge_access (
  user_id   uuid primary key references auth.users (id) on delete cascade,
  name      text not null,
  added_at  timestamptz not null default now()
);
alter table public.ge_access enable row level security;
revoke all on public.ge_access from anon, authenticated;

-- The three, by whole name, any case. Safe to run twice.
insert into public.ge_access (user_id, name)
select p.id, p.name
  from public.profiles p
 where lower(regexp_replace(trim(coalesce(p.name, '')), '\s+', ' ', 'g'))
       in ('andrew grinyer', 'ashley grinyer', 'kevin good')
on conflict (user_id) do nothing;

do $$
declare act text := '';
begin
  if exists (select 1 from information_schema.columns
              where table_schema = 'public' and table_name = 'profiles'
                and column_name = 'active')
  then act := 'and coalesce(p.active, true)';
  end if;
  if exists (select 1 from pg_proc f join pg_namespace n on n.oid = f.pronamespace
              where n.nspname = 'public' and f.proname = 'email_ok')
  then act := act || ' and public.email_ok()';
  end if;

  execute format($f$
    create or replace function public.can_use_ge()
    returns boolean language sql stable security definer set search_path = public as $b$
      select exists (select 1 from public.ge_access a
                       join public.profiles p on p.id = a.user_id
                      where a.user_id = auth.uid() %s);
    $b$ $f$, act);
end $$;
comment on function public.can_use_ge is
  'Who may use the Grinyer Environmental section: the logins listed in ge_access '
  '(Andrew Grinyer, Ashley Grinyer, Kevin Good; Andrew, 1 December). A list of who may.';
revoke all on function public.can_use_ge() from public, anon;
grant execute on function public.can_use_ge() to authenticated;

-- ---------- 2. the document library -----------------------------------
create table if not exists public.ge_documents (
  id            uuid primary key default gen_random_uuid(),
  folder        text not null check (folder in ('cb_shield', 'hydroguard')),
  title         text not null,
  file_name     text not null,
  path          text not null unique,      -- in the ge-documents bucket
  size_bytes    bigint,
  content_type  text,
  uploaded_by   uuid default auth.uid(),
  uploaded_by_name text,
  uploaded_at   timestamptz not null default now()
);
alter table public.ge_documents enable row level security;
revoke all on public.ge_documents from anon, authenticated;
grant select, insert, delete on public.ge_documents to authenticated;

create or replace function public.ge_documents_stamp()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.uploaded_at := now();
  new.uploaded_by := auth.uid();
  new.uploaded_by_name := (select name from public.profiles where id = auth.uid());
  if new.path not like new.folder || '/%' then
    raise exception 'A document must be kept under its own folder';
  end if;
  return new;
end $$;
drop trigger if exists ge_documents_stamp on public.ge_documents;
create trigger ge_documents_stamp before insert on public.ge_documents
  for each row execute function public.ge_documents_stamp();

drop policy if exists ge_documents_read   on public.ge_documents;
drop policy if exists ge_documents_add    on public.ge_documents;
drop policy if exists ge_documents_remove on public.ge_documents;
create policy ge_documents_read   on public.ge_documents for select to authenticated using (public.can_use_ge());
create policy ge_documents_add    on public.ge_documents for insert to authenticated with check (public.can_use_ge());
create policy ge_documents_remove on public.ge_documents for delete to authenticated using (public.can_use_ge());

-- ---------- 3. entrant and attendant names ----------------------------
create table if not exists public.ge_crew_names (
  name        text primary key,
  added_by_name text,
  added_at    timestamptz not null default now()
);
alter table public.ge_crew_names enable row level security;
revoke all on public.ge_crew_names from anon, authenticated;
grant select, insert on public.ge_crew_names to authenticated;
insert into public.ge_crew_names (name, added_by_name) values
  ('Andrew Grinyer', 'Andrew, 1 December'),
  ('Kevin Good',     'Andrew, 1 December'),
  ('Scott Astley',   'Andrew, 1 December'),
  ('Larry Ferriman', 'Andrew, 1 December')
on conflict (name) do nothing;

-- Andrew, 1 December: the DHA supervisor is picked from this list and
-- comes with their number. A number already here is left as it is.
alter table public.ge_crew_names add column if not exists phone text;
update public.ge_crew_names n set phone = v.phone
  from (values ('Andrew Grinyer', '519 820 6386'), ('Kevin Good',     '416 986 0690'),
               ('Larry Ferriman', '647 519 5711'), ('Scott Astley',   '905 691 1773')) v(name, phone)
 where n.name = v.name and coalesce(n.phone, '') = '';

create or replace function public.ge_crew_names_stamp()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.name := regexp_replace(trim(new.name), '\s+', ' ', 'g');
  if new.name = '' then raise exception 'A name is needed'; end if;
  new.added_at := now();
  new.added_by_name := (select name from public.profiles where id = auth.uid());
  return new;
end $$;
drop trigger if exists ge_crew_names_stamp on public.ge_crew_names;
create trigger ge_crew_names_stamp before insert on public.ge_crew_names
  for each row execute function public.ge_crew_names_stamp();

drop policy if exists ge_crew_names_read on public.ge_crew_names;
drop policy if exists ge_crew_names_add  on public.ge_crew_names;
create policy ge_crew_names_read on public.ge_crew_names for select to authenticated using (public.can_use_ge());
create policy ge_crew_names_add  on public.ge_crew_names for insert to authenticated with check (public.can_use_ge());

-- ---------- 4. submitted forms ----------------------------------------
create table if not exists public.ge_form_submissions (
  id            uuid primary key default gen_random_uuid(),
  form_type     text not null check (form_type in ('dha', 'csp')),
  submitted_at  timestamptz not null default now(),
  form_date     date,
  site          text,
  project       text,                       -- DHA project / PO, permit number on a permit
  structure_ids text,
  payload       jsonb not null,
  photo_path    text,                       -- in the ge-form-photos bucket
  gas_out_of_range boolean not null default false,
  submitted_by  uuid,
  submitted_by_name text
);
create index if not exists ge_form_submissions_when on public.ge_form_submissions (submitted_at desc);
alter table public.ge_form_submissions enable row level security;
revoke all on public.ge_form_submissions from anon, authenticated;
grant select, insert on public.ge_form_submissions to authenticated;

-- The database stamps the time and the person, checks where the photo
-- sits, and works out from the readings themselves whether any gas
-- reading was out of range, with the same limits as the form:
-- O2 below 19.5 or above 23.0, LEL 10 or more, CO 25 or more, H2S 10 or more.
create or replace function public.ge_num(t text)
returns numeric language plpgsql immutable as $$
begin
  return nullif(trim(t), '')::numeric;
exception when others then return null;
end $$;

create or replace function public.ge_form_stamp()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.submitted_at := now();
  new.submitted_by := auth.uid();
  new.submitted_by_name := (select name from public.profiles where id = auth.uid());
  if new.photo_path is not null
     and new.photo_path !~ ('^[0-9]{4}/[0-9]{2}/' || new.id::text || '\.png$') then
    raise exception 'The photo must be kept at yyyy/mm/<id>.png';
  end if;
  new.gas_out_of_range := coalesce((
    select bool_or(
             (public.ge_num(g->>'o') is not null and (public.ge_num(g->>'o') < 19.5 or public.ge_num(g->>'o') > 23))
          or coalesce(public.ge_num(g->>'l') >= 10, false)
          or coalesce(public.ge_num(g->>'c') >= 25, false)
          or coalesce(public.ge_num(g->>'h') >= 10, false))
      from jsonb_array_elements(case when jsonb_typeof(new.payload->'gas') = 'array'
                                     then new.payload->'gas' else '[]'::jsonb end) g), false);
  return new;
end $$;
drop trigger if exists ge_form_stamp on public.ge_form_submissions;
create trigger ge_form_stamp before insert on public.ge_form_submissions
  for each row execute function public.ge_form_stamp();

-- Once submitted, a form is never changed or deleted, by anybody.
create or replace function public.ge_form_keep()
returns trigger language plpgsql as $$
begin
  raise exception 'A submitted safety form is a record and cannot be changed or deleted';
end $$;
drop trigger if exists ge_form_keep on public.ge_form_submissions;
create trigger ge_form_keep before update or delete on public.ge_form_submissions
  for each row execute function public.ge_form_keep();
drop trigger if exists ge_form_keep_truncate on public.ge_form_submissions;
create trigger ge_form_keep_truncate before truncate on public.ge_form_submissions
  for each statement execute function public.ge_form_keep();

drop policy if exists ge_forms_read on public.ge_form_submissions;
drop policy if exists ge_forms_add  on public.ge_form_submissions;
create policy ge_forms_read on public.ge_form_submissions for select to authenticated using (public.can_use_ge());
create policy ge_forms_add  on public.ge_form_submissions for insert to authenticated with check (public.can_use_ge());

-- ---------- 5. storage: the two buckets -------------------------------
-- Both private. Documents up to 50 MB; form photos up to 20 MB, PNG only.
insert into storage.buckets (id, name, public, file_size_limit)
values ('ge-documents', 'ge-documents', false, 52428800)
on conflict (id) do nothing;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('ge-form-photos', 'ge-form-photos', false, 20971520, array['image/png'])
on conflict (id) do nothing;

drop policy if exists ge_documents_files_read   on storage.objects;
drop policy if exists ge_documents_files_add    on storage.objects;
drop policy if exists ge_documents_files_remove on storage.objects;
drop policy if exists ge_form_photos_read on storage.objects;
drop policy if exists ge_form_photos_add  on storage.objects;
create policy ge_documents_files_read on storage.objects for select to authenticated
  using (bucket_id = 'ge-documents' and public.can_use_ge());
create policy ge_documents_files_add on storage.objects for insert to authenticated
  with check (bucket_id = 'ge-documents' and public.can_use_ge()
              and split_part(name, '/', 1) in ('cb_shield', 'hydroguard'));
create policy ge_documents_files_remove on storage.objects for delete to authenticated
  using (bucket_id = 'ge-documents' and public.can_use_ge());
-- Photos: read and add only. No update and no delete policy, so a photo
-- once kept cannot be replaced or removed from a page.
create policy ge_form_photos_read on storage.objects for select to authenticated
  using (bucket_id = 'ge-form-photos' and public.can_use_ge());
create policy ge_form_photos_add on storage.objects for insert to authenticated
  with check (bucket_id = 'ge-form-photos' and public.can_use_ge()
              and name ~ '^[0-9]{4}/[0-9]{2}/[0-9a-f-]{36}\.png$');

-- ---------- 6. each employee's training --------------------------------
-- Andrew, 1 December: a space for each employee's safety training:
-- WHMIS, Working at Heights, Confined Space, and Four or Five Step
-- (Worker Health and Safety Awareness in 4 Steps, Supervisor in 5 Steps).
-- The employees are the names in ge_crew_names, the same list as the
-- entrant and attendant drop downs. "Share my training" emails one PDF
-- of a person's certificates through the ge-share-training function,
-- which reads them as the person pressing the button, so it can only
-- send what that login may see here. Every share is logged.
create table if not exists public.ge_training (
  id            uuid primary key default gen_random_uuid(),
  person        text not null references public.ge_crew_names (name) on update cascade,
  course        text not null check (course in ('whmis', 'heights', 'confined', 'steps')),
  file_name     text not null,
  path          text not null unique,      -- in the ge-training bucket
  content_type  text,
  size_bytes    bigint,
  completed_on  date,
  expires_on    date,
  uploaded_by_name text,
  uploaded_at   timestamptz not null default now()
);
create index if not exists ge_training_person on public.ge_training (person, course);
alter table public.ge_training enable row level security;
revoke all on public.ge_training from anon, authenticated;
grant select, insert, delete on public.ge_training to authenticated;

create or replace function public.ge_training_stamp()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.uploaded_at := now();
  new.uploaded_by_name := (select name from public.profiles where id = auth.uid());
  if new.path not like new.course || '/%' then
    raise exception 'A certificate must be kept under its own course';
  end if;
  return new;
end $$;
drop trigger if exists ge_training_stamp on public.ge_training;
create trigger ge_training_stamp before insert on public.ge_training
  for each row execute function public.ge_training_stamp();

drop policy if exists ge_training_read   on public.ge_training;
drop policy if exists ge_training_add    on public.ge_training;
drop policy if exists ge_training_remove on public.ge_training;
create policy ge_training_read   on public.ge_training for select to authenticated using (public.can_use_ge());
create policy ge_training_add    on public.ge_training for insert to authenticated with check (public.can_use_ge());
create policy ge_training_remove on public.ge_training for delete to authenticated using (public.can_use_ge());

create table if not exists public.ge_training_shares (
  id            uuid primary key default gen_random_uuid(),
  person        text not null,
  email         text not null,
  files         integer,
  sent_by_name  text,
  sent_at       timestamptz not null default now()
);
alter table public.ge_training_shares enable row level security;
revoke all on public.ge_training_shares from anon, authenticated;
grant select, insert on public.ge_training_shares to authenticated;
create or replace function public.ge_training_shares_stamp()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.sent_at := now();
  new.sent_by_name := (select name from public.profiles where id = auth.uid());
  return new;
end $$;
drop trigger if exists ge_training_shares_stamp on public.ge_training_shares;
create trigger ge_training_shares_stamp before insert on public.ge_training_shares
  for each row execute function public.ge_training_shares_stamp();
drop policy if exists ge_training_shares_read on public.ge_training_shares;
drop policy if exists ge_training_shares_add  on public.ge_training_shares;
create policy ge_training_shares_read on public.ge_training_shares for select to authenticated using (public.can_use_ge());
create policy ge_training_shares_add  on public.ge_training_shares for insert to authenticated with check (public.can_use_ge());

-- Andrew, 1 December: library documents and submitted forms can be
-- emailed too (Share by email, the same function). Every one is logged.
create table if not exists public.ge_email_shares (
  id            uuid primary key default gen_random_uuid(),
  kind          text not null check (kind in ('document', 'form')),
  ref           uuid not null,
  title         text,
  email         text not null,
  sent_by_name  text,
  sent_at       timestamptz not null default now()
);
alter table public.ge_email_shares enable row level security;
revoke all on public.ge_email_shares from anon, authenticated;
grant select, insert on public.ge_email_shares to authenticated;
drop trigger if exists ge_email_shares_stamp on public.ge_email_shares;
create trigger ge_email_shares_stamp before insert on public.ge_email_shares
  for each row execute function public.ge_training_shares_stamp();
drop policy if exists ge_email_shares_read on public.ge_email_shares;
drop policy if exists ge_email_shares_add  on public.ge_email_shares;
create policy ge_email_shares_read on public.ge_email_shares for select to authenticated using (public.can_use_ge());
create policy ge_email_shares_add  on public.ge_email_shares for insert to authenticated with check (public.can_use_ge());

-- Certificates: PDF or a photo (PNG or JPEG), up to 25 MB each.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('ge-training', 'ge-training', false, 26214400,
        array['application/pdf', 'image/png', 'image/jpeg'])
on conflict (id) do nothing;
drop policy if exists ge_training_files_read   on storage.objects;
drop policy if exists ge_training_files_add    on storage.objects;
drop policy if exists ge_training_files_remove on storage.objects;
create policy ge_training_files_read on storage.objects for select to authenticated
  using (bucket_id = 'ge-training' and public.can_use_ge());
create policy ge_training_files_add on storage.objects for insert to authenticated
  with check (bucket_id = 'ge-training' and public.can_use_ge()
              and split_part(name, '/', 1) in ('whmis', 'heights', 'confined', 'steps'));
create policy ge_training_files_remove on storage.objects for delete to authenticated
  using (bucket_id = 'ge-training' and public.can_use_ge());

notify pgrst, 'reload schema';

-- ---------- 7. who has access now -------------------------------------
-- The result shows the three names and whether each has a login on the
-- list. "No login with this name" means make that login (People and
-- logins on the tools site), then run this file again.
select w.name as person,
       case when a.user_id is not null then 'Has access'
            when p.id is not null then 'Login found, not on the list'
            else 'No login with this name' end as grinyer_environmental
  from (values ('Andrew Grinyer'), ('Ashley Grinyer'), ('Kevin Good')) w(name)
  left join public.profiles p
         on lower(regexp_replace(trim(coalesce(p.name, '')), '\s+', ' ', 'g')) = lower(w.name)
  left join public.ge_access a on a.user_id = p.id;
