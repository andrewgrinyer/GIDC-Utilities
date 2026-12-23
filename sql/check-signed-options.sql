-- ====================================================================
--  CHECK SIGNED OPTIONS (measurement app 2.84)
--  Run this in the Supabase SQL editor. SAFE TO RUN TWICE: it only
--  reads. No job is changed by running it.
-- ====================================================================
--
--  Andrew, 3 December 2026: doors added on Option B were showing up on
--  the signed Option A. Before 2.84, a door opening added while working
--  on another option also went onto the signed option the next time it
--  was opened, with that option's door choices.
--
--  This lists every job with more than one option and a signed option,
--  and for each, how many door openings the signed option has now that
--  it did not have when the customer signed.
--
--  extra_doors above 0 means the signed option was changed this way.
--  Open the job in the app, pick the signed option on Review order, and
--  press "Put back what was signed".
--
--  It cannot see door choices that were changed on the signed option
--  itself after signing (that is a normal change order). The review shows
--  those as "has changed since" in red.
-- ====================================================================

with signed as (
  select j.id, j.customer, j.updated, j.data ->> 'quoteNo' as quote_no,
         j.data -> 'qt' as qt,
         j.data -> 'openings' as openings,
         coalesce(j.data -> 'signed' ->> 'opt', 'A') as opt,
         j.data -> 'signed' ->> 'at' as signed_at,
         j.data -> 'signed' ->> 'name' as signed_by
  from jobs j
  where j.data -> 'signed' ->> 'at' is not null
    and jsonb_typeof(j.data -> 'qt' -> 'opts') = 'object'
    and (select count(*) from jsonb_object_keys(j.data -> 'qt' -> 'opts')) > 1
),
contract as (
  select s.*,
         (select r -> 'data' -> 'ops'
            from jsonb_array_elements(coalesce(s.qt -> 'opts' -> s.opt -> 'revs', '[]'::jsonb)) r
           where exists (select 1 from jsonb_array_elements(coalesce(r -> 'events', '[]'::jsonb)) e
                          where e ->> 'kind' = 'contract' and e ->> 'signedAt' = s.signed_at)
           limit 1) as signed_ops
  from signed s
),
now_ops as (
  select c.*,
         case when coalesce(c.qt ->> 'active', 'A') = c.opt
              then (select coalesce(jsonb_agg(o ->> 'id'), '[]'::jsonb) from jsonb_array_elements(coalesce(c.openings, '[]'::jsonb)) o)
              else (select coalesce(jsonb_agg(k), '[]'::jsonb) from jsonb_object_keys(coalesce(c.qt -> 'opts' -> c.opt -> 'data' -> 'ops', '{}'::jsonb)) k)
         end as current_ids
  from contract c
)
select n.customer,
       n.quote_no,
       n.opt as signed_option,
       left(n.signed_at, 10) as signed_on,
       n.signed_by,
       case when n.signed_ops is null then null
            else (select count(*) from jsonb_array_elements_text(n.current_ids) i
                   where not (n.signed_ops ? i)) end as extra_doors,
       case when n.signed_ops is null then 'signed before options were kept, check by eye' else '' end as note,
       n.id as job_id
from now_ops n
order by extra_doors desc nulls last, n.updated desc;
