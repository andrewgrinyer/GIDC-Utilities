-- SAFE TO RUN TWICE. Read only: which sign ins look like a shop TV / board login, and what roles exist.
select (select jsonb_agg(jsonb_build_object('role', r, 'count', c) order by r)
          from (select coalesce(role, '(none)') r, count(*) c from profiles group by 1) x) as roles,
       (select jsonb_agg(jsonb_build_object('name', p.name, 'login', u.email, 'role', p.role, 'active', p.active,
                 'last_sign_in', u.last_sign_in_at, 'created', u.created_at))
          from profiles p left join auth.users u on u.id = p.id
         where p.name ~* '(tv|board|shop|display|screen|kiosk|production)'
            or u.email ~* '(tv|board|display|screen|kiosk|production)'
            or u.email ilike '%@shop.gidc.ca'
            or p.role not in ('admin','user','sales','manufacturing','installer','sanding','painting','dealer','dealer_admin')) as candidates;
