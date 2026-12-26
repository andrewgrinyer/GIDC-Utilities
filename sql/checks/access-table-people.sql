-- READ ONLY check. SAFE TO RUN TWICE (changes nothing).
-- Who has access to what (26 Dec 2026): every login with every profiles column,
-- the dealer it belongs to, and its sign in state. No passwords are read.
select coalesce(jsonb_agg(row order by row->>'kind', row->>'name'), '[]') as people from (
  select coalesce(to_jsonb(p), jsonb_build_object('name', '(no profile row)'))
         || jsonb_build_object(
              'kind', 'login',
              'login_email', u.email,
              'created', u.created_at::date,
              'last_sign_in', u.last_sign_in_at,
              'confirmed', u.email_confirmed_at is not null,
              'has_password', coalesce(u.encrypted_password, '') <> '',
              'banned_until', u.banned_until,
              'providers', u.raw_app_meta_data->'providers',
              'dealer_row', (select to_jsonb(d) - array['address','phone','notes','logo','logo_url']
                               from public.dealers d where d.id::text = to_jsonb(p)->>'dealer_id')) as row
    from auth.users u left join public.profiles p on p.id = u.id
  union all
  select to_jsonb(p) || jsonb_build_object('kind', 'profile without login')
    from public.profiles p where not exists (select 1 from auth.users u where u.id = p.id)
) x;
-- Every dealer company, with how many logins belong to it.
select coalesce(jsonb_agg(jsonb_build_object('name', d.name, 'active', d.active, 'tag', d.access_tag,
         'logins', (select count(*) from public.profiles p where p.dealer_id = d.id)) order by d.name), '[]') as dealers
  from public.dealers d;
