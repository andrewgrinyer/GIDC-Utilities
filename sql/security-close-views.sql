-- ====================================================================
--  VIEWS FOLLOW THE ACCESS RULES                        (21 Dec 2026)
--  Safe to run twice. Changes who may read, never any data.
-- ====================================================================
--  A view answers with its owner's rights unless told otherwise, so it
--  walks past the access rules on the tables under it, and Supabase lets
--  the public key read every new view.
--
--  After this: no view answers without a sign in, and portal_users and
--  dealer_orders_unmatched follow the rules of the tables under them. An
--  administrator still sees every login (the People screen) and the
--  server key still sees everything.
--
--  It checks itself as a real administrator before finishing. If the
--  People list would come up short, it stops and nothing is changed.
-- ====================================================================
do $$
declare
  v record; boss uuid; want int; got int; want_d int; got_d int;
begin
  for v in select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
            where n.nspname = 'public' and c.relkind = 'v' loop
    execute format('revoke all on public.%I from public, anon', v.relname);
    if v.relname in ('portal_users', 'dealer_orders_unmatched') then
      execute format('alter view public.%I set (security_invoker = true)', v.relname);
    end if;
  end loop;

  -- read as json: not every database has the active or dealer_name column
  select p.id into boss from public.profiles p
   where p.role = 'admin' and coalesce((to_jsonb(p) ->> 'active')::boolean, true) limit 1;
  if boss is null then raise exception 'No administrator to check with. Nothing changed.'; end if;
  select count(*), count(d.name) into want, want_d
    from public.profiles p left join public.dealers d on d.id = p.dealer_id;

  perform set_config('request.jwt.claims', json_build_object('sub', boss, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', boss::text, true);
  execute 'set local role authenticated';
  select count(*), count(to_jsonb(u) ->> 'dealer_name') into got, got_d from public.portal_users u;
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
  if not exists (select 1 from information_schema.columns where table_schema = 'public'
                  and table_name = 'portal_users' and column_name = 'dealer_name') then got_d := want_d; end if;
  if got <> want or got_d <> want_d then
    raise exception 'An administrator would see % of % logins. Nothing changed.', got, want;
  end if;
end $$;

select 'views open without a sign in' as what,
       count(*) filter (where has_table_privilege('anon', c.oid, 'select'))::text as value
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'v';
