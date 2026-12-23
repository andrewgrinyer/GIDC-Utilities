-- ====================================================================
--  GO BACKS: WHO ACTUALLY CREATED EACH ONE
--  Run this in the Supabase SQL editor. Safe to run twice, and safe in
--  any order with the other files in sql/. It only adds a column, two
--  triggers and fills blanks: no go back is deleted and nothing typed
--  on a go back (customer, cause, installers, amounts) is changed.
-- ====================================================================
--
--  Andrew, 10 December 2026: "for the go back tool, can we add a field to
--  show who actually created the go back".
--
--  Until now the name came from the page (filed_by_name, whatever the
--  phone said the person was called, or the login email when the phone
--  was offline). From now on the database writes it itself:
--    created_by      the login that saved the go back (auth.uid()),
--                    stamped on insert, never changeable afterwards
--    filed_by_name   that login's name from profiles, at the moment it
--                    was saved, so it cannot be blank or made up
--
--  Existing go backs: created_by is filled where the saved name (or
--  email) matches exactly one person in profiles. The name is tidied
--  from an email to the person's real name where it was one. A go back
--  nobody can be matched to keeps the name it was saved with. The last
--  query lists every go back and who created it, so the blanks show.
-- ====================================================================

-- If the live table already has a created_by that is not a login id,
-- stop here before anything changes, rather than guess.
do $$ begin
  if exists (select 1 from information_schema.columns
              where table_schema = 'public' and table_name = 'go_backs'
                and column_name = 'created_by' and data_type <> 'uuid') then
    raise exception 'go_backs.created_by is already there and is not a login id. Nothing was changed. Send Andrew''s Claude this message.';
  end if;
end $$;

alter table public.go_backs add column if not exists created_by uuid;
alter table public.go_backs alter column created_by set default auth.uid();

-- Stamp on the way in. With a login (the tools site) the login wins over
-- anything the page sent. With no login (the SQL editor) leave it be.
create or replace function public.gidc_goback_stamp_creator()
returns trigger language plpgsql security definer set search_path = public as $$
declare who text;
begin
  if auth.uid() is not null then
    new.created_by := auth.uid();
    select nullif(btrim(regexp_replace(p.name, '\s+', ' ', 'g')), '')
      into who from profiles p where p.id = auth.uid();
    new.filed_by_name := coalesce(who, nullif(btrim(new.filed_by_name), ''),
                                  (select u.email from auth.users u where u.id = auth.uid()));
  end if;
  return new;
end $$;

drop trigger if exists gidc_goback_stamp_creator on public.go_backs;
create trigger gidc_goback_stamp_creator before insert on public.go_backs
  for each row execute function public.gidc_goback_stamp_creator();

-- Who created it stays put when the office changes the status or note.
create or replace function public.gidc_goback_keep_creator()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null then
    new.created_by := old.created_by;
    new.filed_by_name := old.filed_by_name;
  end if;
  return new;
end $$;

drop trigger if exists gidc_goback_keep_creator on public.go_backs;
create trigger gidc_goback_keep_creator before update on public.go_backs
  for each row execute function public.gidc_goback_keep_creator();

-- Fill the old ones: match the saved name to exactly one profile name,
-- or the saved email to exactly one login.
with tidy as (
  select g.id, lower(btrim(regexp_replace(g.filed_by_name, '\s+', ' ', 'g'))) as said
  from public.go_backs g
  where g.created_by is null and nullif(btrim(g.filed_by_name), '') is not null
), by_name as (
  select t.id, min(p.id::text)::uuid as pid, count(*) as n
  from tidy t join public.profiles p
    on lower(btrim(regexp_replace(p.name, '\s+', ' ', 'g'))) = t.said
  group by t.id
), by_email as (
  select t.id, min(u.id::text)::uuid as pid, count(*) as n
  from tidy t join auth.users u on lower(u.email) = t.said
  group by t.id
)
update public.go_backs g
   set created_by = coalesce(
         (select b.pid from by_name b where b.id = g.id and b.n = 1),
         (select e.pid from by_email e where e.id = g.id and e.n = 1))
 where g.created_by is null
   and g.id in (select id from by_name where n = 1
                union select id from by_email where n = 1);

-- Where an old one was saved under an email (phone offline), show the
-- person's name instead.
update public.go_backs g
   set filed_by_name = btrim(regexp_replace(p.name, '\s+', ' ', 'g'))
  from public.profiles p
 where p.id = g.created_by
   and g.filed_by_name like '%@%'
   and nullif(btrim(p.name), '') is not null;

-- What it looks like now. Blank Created By = nobody could be matched.
select g.created_at::date as filed_on,
       g.customer_name,
       coalesce(nullif(btrim(g.filed_by_name), ''), '(nobody recorded)') as created_by,
       case when g.created_by is null then 'not linked to a login'
            else 'linked to a login' end as checked
  from public.go_backs g
 order by g.created_at desc;
