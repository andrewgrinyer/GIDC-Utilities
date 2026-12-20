-- TEST ONLY. NEVER RUN THIS IN SUPABASE. A small stand in for Supabase
-- storage: the two tables the GE file writes policies and buckets into.
create schema if not exists storage;
create table if not exists storage.buckets(id text primary key, name text, public boolean,
  file_size_limit bigint, allowed_mime_types text[]);
create table if not exists storage.objects(id uuid primary key default gen_random_uuid(),
  bucket_id text references storage.buckets, name text, owner uuid default auth.uid());
alter table storage.objects enable row level security;
grant usage on schema storage to authenticated;
grant select, insert, update, delete on storage.objects to authenticated;
