-- SAFE TO RUN TWICE. Changes one login only.
-- Andrew, 20 Dec 2026: Zak Simpson's login could still see most apps after
-- the Sanding role went live (Tools 3.48). His team access was still
-- Manufacturing; it becomes Sanding. Only the row that is still
-- Manufacturing changes, so running it again does nothing. To undo, set
-- him back to Manufacturing on the People screen.
update public.profiles
   set role = 'sanding'
 where lower(email) = 'zsimpson@shop.gidc.ca' and role = 'manufacturing';
select name, email, role from public.profiles where lower(email) = 'zsimpson@shop.gidc.ca';
