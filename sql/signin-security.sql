-- ====================================================================
--  SIGN IN: THE ADMINISTRATOR CODE AND SIGN OUT TIMES   (21 Dec 2026)
--  Safe to run twice. Settings you have changed are kept.
-- ====================================================================
--  1. A login with a code set up (authenticator) is refused by the
--     database until the code has been given. Face ID counts instead,
--     because it needs the phone and the face. A login with neither is
--     not touched, so nobody is locked out by running this.
--     signin_settings.require_admin_code (off) makes every administrator
--     have one. Turn it on only when they have all set theirs up.
--  2. Sign out times by group, in signin_limits:
--        admin    12 hours idle, 7 days at most
--        office    3 days idle, 30 days at most   (user, sales)
--        shop      signed out every night at 3:00 (manufacturing, sanding, painting)
--        other    14 days idle, 30 days at most   (installers, dealers)
--     A Production TV login, or one in signin_exempt, is never signed out.
--  3. A Production TV login may only read what the board shows (tv-role.sql).
--     Every other request is refused here, whatever the other rules say.
--     Checked every 15 minutes by pg_cron. A page already open can go on
--     for up to an hour, until its pass runs out.
--  Undo: alter role authenticator reset pgrst.db_pre_request;
--        notify pgrst, 'reload config';
--        select cron.unschedule('gidc sign out');
-- ====================================================================
create table if not exists public.signin_settings (
  id int primary key default 1 check (id = 1),
  require_admin_code boolean not null default false);
insert into public.signin_settings (id) values (1) on conflict (id) do nothing;
create table if not exists public.signin_limits (
  grp text primary key, idle interval, longest interval, nightly boolean not null default false);
insert into public.signin_limits (grp, idle, longest, nightly) values
  ('admin',  '12 hours', '7 days',  false),
  ('office', '3 days',   '30 days', false),
  ('shop',   null,       null,      true),
  ('other',  '14 days',  '30 days', false)
on conflict (grp) do nothing;
create table if not exists public.signin_exempt (
  user_id uuid primary key references auth.users(id) on delete cascade, why text);
alter table public.signin_settings enable row level security;
alter table public.signin_limits   enable row level security;
alter table public.signin_exempt   enable row level security;
revoke all on public.signin_settings, public.signin_limits, public.signin_exempt from public, anon, authenticated;

-- what the signed in login still owes: null, 'code' or 'setup'
create or replace function public.gidc_signin_owes()
returns text language plpgsql stable security definer set search_path = '' as $$
declare j jsonb := auth.jwt(); u uuid := auth.uid();
begin
  if u is null then return null; end if;
  if j ->> 'aal' = 'aal2' then return null; end if;
  -- a passkey sign in. Entries are {method, timestamp}
  if jsonb_typeof(j -> 'amr') = 'array'
     and exists (select 1 from jsonb_array_elements(j -> 'amr') a
                  where (case when jsonb_typeof(a) = 'object' then a ->> 'method' else a #>> '{}' end) = 'passkey')
    then return null; end if;
  if exists (select 1 from auth.mfa_factors f where f.user_id = u and f.status = 'verified') then return 'code'; end if;
  if (select s.require_admin_code from public.signin_settings s where s.id = 1)
     and exists (select 1 from public.profiles p where p.id = u and p.role = 'admin') then return 'setup'; end if;
  return null;
end $$;
revoke all on function public.gidc_signin_owes() from public, anon, authenticated;

-- the question the sign in screen asks
create or replace function public.gidc_signin_state()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare u uuid := auth.uid(); r text; live boolean;
begin
  if u is null then return '{}'::jsonb; end if;
  select p.role, coalesce((to_jsonb(p) ->> 'active')::boolean, true) into r, live from public.profiles p where p.id = u;
  return jsonb_build_object(
    'need', public.gidc_signin_owes(),
    'admin', coalesce(r = 'admin' and live, false),
    'has_code', exists (select 1 from auth.mfa_factors f where f.user_id = u and f.status = 'verified'),
    -- shop logins are used on shared iPads, so Face ID is never offered to them
    'face_ok', coalesce(live, false) and coalesce(r, '') not in ('manufacturing', 'sanding', 'painting', 'tv'));
end $$;
revoke all on function public.gidc_signin_state() from public, anon;
grant execute on function public.gidc_signin_state() to authenticated;

-- run by the API before every request
create or replace function public.gidc_request_check()
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'authenticated' then return; end if;
  if current_setting('request.path', true) in ('/rpc/gidc_signin_state', 'rpc/gidc_signin_state') then return; end if;
  if public.gidc_signin_owes() is not null then
    raise sqlstate 'PT401' using message = 'Your sign in code is needed', hint = 'Sign in again and give the code.';
  end if;
  if exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'tv')
     and not (coalesce(current_setting('request.method', true), '') in ('GET', 'HEAD')
              and ltrim(coalesce(current_setting('request.path', true), ''), '/') in
                  ('profiles', 'production_board_state', 'production_board_lines', 'production_board_installs', 'cut_miscuts')) then
    raise sqlstate 'PT403' using message = 'The TV login only opens the production board';
  end if;
end $$;
revoke all on function public.gidc_request_check() from public;
grant execute on function public.gidc_request_check() to anon, authenticated;
do $$ begin execute 'grant execute on function public.gidc_request_check() to service_role'; exception when undefined_object then null; end $$;

-- an administrator helps somebody who lost their phone
create or replace function public.gidc_reset_signin(p_user uuid)
returns text language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() or public.gidc_signin_owes() is not null then raise exception 'Administrators only'; end if;
  if p_user = auth.uid() then raise exception 'Another administrator has to do this for you'; end if;
  delete from auth.mfa_factors where user_id = p_user;
  if to_regclass('auth.webauthn_credentials') is not null then
    execute 'delete from auth.webauthn_credentials where user_id = $1' using p_user; end if;
  delete from auth.sessions where user_id = p_user;
  return 'Code and Face ID removed, and signed out everywhere';
end $$;
revoke all on function public.gidc_reset_signin(uuid) from public, anon;
grant execute on function public.gidc_reset_signin(uuid) to authenticated;

-- who would be signed out right now (used by the job, and to look first)
create or replace function public.gidc_ended_sessions(p_now timestamptz default now())
returns table (session_id uuid, grp text) language sql stable security definer set search_path = '' as $$
  with s as (
    select x.id, x.created_at, greatest(x.created_at, x.refreshed_at at time zone 'UTC') as used,
           case when p.role = 'admin' then 'admin' when p.role in ('user', 'sales') then 'office'
                when p.role in ('manufacturing', 'sanding', 'painting') then 'shop' else 'other' end as grp
      from auth.sessions x left join public.profiles p on p.id = x.user_id
     where p.role is distinct from 'tv'
       and not exists (select 1 from public.signin_exempt e where e.user_id = x.user_id)),
  night as (select case when (p_now at time zone 'America/Toronto')::time >= '03:00'
                        then date_trunc('day', p_now at time zone 'America/Toronto')
                        else date_trunc('day', p_now at time zone 'America/Toronto') - interval '1 day' end + interval '3 hours' as at)
  select s.id, s.grp from s join public.signin_limits l on l.grp = s.grp cross join night
   where s.used < p_now - l.idle or s.created_at < p_now - l.longest
      or (l.nightly and s.created_at < night.at at time zone 'America/Toronto');
$$;
create or replace function public.gidc_sign_out_old()
returns int language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  delete from auth.sessions where id in (select session_id from public.gidc_ended_sessions());
  get diagnostics n = row_count; return n;
end $$;
revoke all on function public.gidc_ended_sessions(timestamptz) from public, anon, authenticated;
revoke all on function public.gidc_sign_out_old() from public, anon, authenticated;

do $$ begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    execute 'create extension if not exists pg_cron';
    execute $c$select cron.schedule('gidc sign out', '*/15 * * * *', 'select public.gidc_sign_out_old()')$c$;
  end if;
  if exists (select 1 from pg_roles where rolname = 'authenticator') then
    execute $c$alter role authenticator set pgrst.db_pre_request = 'public.gidc_request_check'$c$;
  end if;
end $$;
notify pgrst, 'reload schema';
notify pgrst, 'reload config';

select 'sign out timer' as what, case when exists (select 1 from pg_extension where extname = 'pg_cron') then 'on' else 'NOT ON, no pg_cron' end as value
union all select 'administrators must have a code', case when require_admin_code then 'yes' else 'not yet' end from public.signin_settings;
