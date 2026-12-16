-- Read only check: recent logins and whether their invitation went out. Safe to run twice (reads only).
select (select json_agg(x) from (select u.email, u.created_at::text, u.email_confirmed_at::text, u.recovery_sent_at::text, u.confirmation_sent_at::text,
       u.last_sign_in_at::text, u.updated_at::text,
       (coalesce(u.encrypted_password,'') <> '') as has_password,
       (coalesce(u.recovery_token,'') <> '') as recovery_token_waiting,
       (coalesce(u.confirmation_token,'') <> '') as confirmation_token_waiting,
       p.name
from auth.users u left join public.profiles p on p.id = u.id
where u.email ilike 'savservices%') x) as login,
(select json_agg(y) from (
select created_at::text, payload->>'action' as a, ip_address, payload->>'actor_username' as who
from auth.audit_log_entries where created_at > now() - interval '30 hours'
  and (payload::text ilike '%savservices%' or payload->>'actor_username' ilike '%savservices%')
order by created_at desc limit 30) y) as audit;
