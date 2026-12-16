-- ====================================================================
--  PEOPLE SCREEN: LAST SIGN IN AND WHETHER THE ACCOUNT IS SET UP
--  Run this in the Supabase SQL editor. Safe to run twice, and safe in
--  any order with the other files in sql/. It only makes one read only
--  function: no login, profile or password is changed.
-- ====================================================================
--
--  Andrew, 15 December 2026: "can we add something to see their last
--  login and whether they've created their account?"
--
--  Both facts live in Supabase's own login table, auth.users, which no
--  page may read. This function hands back, for every login, only:
--    last_sign_in_at   when they last signed in (null = never)
--    invited_at        when the invitation was made
--    confirmed_at      when Supabase counts the address confirmed
--    has_password      whether a password has been chosen. A login made
--                      by invitation has none until the person follows
--                      the link and chooses one, so this is "they set up
--                      their account". Never the password itself.
--    created_at        when the login was made
--
--  ADMINISTRATORS ONLY. The function runs with the owner's rights so it
--  can read auth.users, and the WHERE clause asks is_admin(), the same
--  allowlist helper every other rule uses (role = 'admin' and not stood
--  down). Anybody else gets no rows at all. Anonymous callers cannot run
--  it.

create or replace function public.people_login_status()
returns table (id uuid, last_sign_in_at timestamptz, invited_at timestamptz,
               confirmed_at timestamptz, has_password boolean,
               created_at timestamptz)
language sql stable security definer
set search_path = public, auth
as $$
  select u.id, u.last_sign_in_at, u.invited_at, u.email_confirmed_at,
         coalesce(u.encrypted_password, '') <> '', u.created_at
    from auth.users u
   where public.is_admin();
$$;

revoke all on function public.people_login_status() from public;
revoke all on function public.people_login_status() from anon;
grant execute on function public.people_login_status() to authenticated;

notify pgrst, 'reload schema';

-- ====================================================================
--  CHECK: run as yourself in the SQL editor this shows every login (the
--  editor is not a signed in person, so is_admin() is false there and
--  the function itself returns nothing; this query reads the table
--  directly for the count).
-- ====================================================================
select count(*)                                          as logins,
       count(*) filter (where last_sign_in_at is not null) as have_signed_in,
       count(*) filter (where coalesce(encrypted_password, '') <> '') as have_a_password
  from auth.users;
