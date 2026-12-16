-- Read only check: recent logins and dealers, and whether their invitation went out. Safe to run twice (reads only).
select 'login' as kind, u.email, u.created_at::text, u.last_sign_in_at::text as last_sign_in,
       (coalesce(u.encrypted_password,'') <> '') as has_password, p.name, p.dealer_role
from auth.users u left join public.profiles p on p.id = u.id
where u.created_at > now() - interval '10 days'
union all
select 'dealer', null, d.created_at::text, null, null, d.name, null
from public.dealers d where d.created_at > now() - interval '10 days'
order by 3 desc;
