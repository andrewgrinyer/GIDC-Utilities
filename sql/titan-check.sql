-- SAFE TO RUN TWICE. Titan GPS connection check (Andrew 23 Dec 2026: "let's
-- link titan API next"). The titan-check edge function reads Titan's
-- Current Locations once and writes what it saw here, so we can match each
-- Titan unit to GMC 1, GMC 2, Ford and Muffin before the installer app goes
-- live. Read only towards Titan. Nobody on the web can read this table
-- (row level security on, no policies); only the SQL editor and the
-- install Action's read only mode see it.
create table if not exists public.titan_check (
  id          bigserial primary key,
  at          timestamptz not null default now(),
  http_status integer,
  units       integer,
  rows        jsonb not null default '[]'::jsonb,
  note        text
);
alter table public.titan_check enable row level security;
revoke all on public.titan_check from anon, authenticated;
