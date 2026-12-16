-- Read only check: recent logins and whether their invitation went out. Safe to run twice (reads only).
select u.email, u.created_at, u.invited_at, u.confirmation_sent_at, u.last_sign_in_at,
       (coalesce(u.encrypted_password,'') <> '') as has_password,
       p.name, p.role, p.dealer_role, p.dealer_id,
       (select d.name from public.dealers d where d.id::text = p.dealer_id::text) as dealer
from auth.users u left join public.profiles p on p.id = u.id
where u.created_at > now() - interval '10 days'
order by u.created_at desc;
