-- =====================================================================
--  GIDC · Hardware Scan Test: codes taught by staff (22 Dec 2026)
--
--  SAFE TO RUN TWICE. The table is "create table if not exists", the
--  functions are "create or replace", the trigger and policies are dropped
--  and created again.
--  Needs nothing else first (profiles from the login files).
--
--  Andrew, 22 Dec 2026: a test tool to see if a hand scanner or a phone
--  camera reads the bar code on a Schlage box and identifies the handle
--  properly, before it goes into the handle tool. The official Schlage
--  list is a file on the tools site (tools-site/hwscan/schlage-codes.json).
--  A code that is not on it is never guessed: staff may pick the handle
--  and save the pair here, kept apart from the official list.
--
--  Nothing here touches stock, orders or Access.
--
--  WHAT IS HERE
--    can_use_hw_scan()   who may: admin, user, manufacturing. An allowlist.
--    hw_scan_learned     one row per taught code.
-- =====================================================================

create or replace function public.can_use_hw_scan()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid()
                    and coalesce(p.active, true)
                    and p.role in ('admin','user','manufacturing'));
$$;
comment on function public.can_use_hw_scan is
  'Who may use the Hardware Scan Test: admin, user and manufacturing (the shop). '
  'An allowlist, so dealers, installers and any role added later are shut out.';

create table if not exists public.hw_scan_learned (
  code          text primary key,          -- the code as the page keys it (GTIN 14 digits, or the text read)
  raw           text not null,             -- exactly what the scanner or camera gave
  symbology     text,                      -- UPC-A, EAN-13, QR ... when the camera knows it
  handle_style  text not null,             -- e.g. "R -Latitude Collins", same names as the Quotation Utility
  function_name text not null,             -- Passage, Privacy, Dummy, Keyed
  finish        text not null,             -- Satin Nickel, Matte Black ...
  pack          text not null default 'Box Pack' check (pack in ('Box Pack','Visual Pack')),
  note          text,
  learned_by    uuid default auth.uid(),
  learned_name  text,
  learned_at    timestamptz not null default now()
);

create or replace function public.hw_scan_learned_who()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.learned_by := auth.uid();
  new.learned_name := (select coalesce(p.name, p.email) from public.profiles p where p.id = auth.uid());
  new.learned_at := now();
  return new;
end $$;

drop trigger if exists hw_scan_learned_who on public.hw_scan_learned;
create trigger hw_scan_learned_who before insert or update on public.hw_scan_learned
  for each row execute function public.hw_scan_learned_who();

alter table public.hw_scan_learned enable row level security;
drop policy if exists hw_scan_learned_read   on public.hw_scan_learned;
drop policy if exists hw_scan_learned_add    on public.hw_scan_learned;
drop policy if exists hw_scan_learned_change on public.hw_scan_learned;
drop policy if exists hw_scan_learned_remove on public.hw_scan_learned;
create policy hw_scan_learned_read   on public.hw_scan_learned for select using (public.can_use_hw_scan());
create policy hw_scan_learned_add    on public.hw_scan_learned for insert with check (public.can_use_hw_scan());
create policy hw_scan_learned_change on public.hw_scan_learned for update using (public.can_use_hw_scan()) with check (public.can_use_hw_scan());
create policy hw_scan_learned_remove on public.hw_scan_learned for delete using (public.can_use_hw_scan());

grant select, insert, update, delete on public.hw_scan_learned to authenticated;
revoke all on public.hw_scan_learned from anon;
