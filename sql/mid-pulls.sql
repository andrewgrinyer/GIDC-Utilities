-- =====================================================================
--  GIDC · Middle door finger pulls on a 3 door bypass (18 Dec 2026)
--
--  SAFE TO RUN TWICE. Only "create or replace" functions and one fill that
--  only ever sets a missing tick to true.
--
--  Andrew 18 Dec: the Quotation Utility tick "Install double middle door
--  finger pulls" (default off) travels to Final Measure (shown ticked) and
--  to the Cutting screen (finger pull holes on the left and right of the
--  middle door). NOTHING about it shows on the dealer portal (Andrew).
--
--  1. The sold order line keeps it as sold.midPulls (true only). These two
--     functions are the same as in sold-jobs-to-portal.sql, with that added.
--  2. Orders made before today get it from their job, once (fill below).
--  3. Final Measure keeps the tech's answer in the line's final.midPulls
--     ('yes' / 'no'); blank = what was sold.
--  4. cut_mid_pulls() gives the Cutting screen the answer per Access order
--     and opening (can_use_cutting() only).
-- =====================================================================

-- 1. the sold line
create or replace function public.gidc_portal_row(l jsonb, n integer)
returns jsonb language sql immutable as $$
  select jsonb_build_object(
    'id',          'mj' || n || '-' || substr(md5(coalesce(l ->> 'opening', '') || ':' || n), 1, 8),
    'opening',     coalesce(l ->> 'opening', ''),
    'location',    coalesce(l ->> 'location', ''),
    'qty',         greatest(coalesce(case when (l ->> 'qty') ~ '^\d+$' then (l ->> 'qty')::int end, 1), 1),
    'productType', coalesce(l ->> 'productType', ''),
    'doorType',    coalesce(l ->> 'doorType', ''),
    'doorStyle',   coalesce(l ->> 'doorStyle', ''),
    'height',      public.gidc_num_or_text(l -> 'height'),
    'width',       public.gidc_num_or_text(l -> 'width'),
    'reRail',      coalesce(l ->> 'reRail', ''),
    'reStile',     coalesce(l ->> 'reStile', ''),
    'paintColour', coalesce(l ->> 'paintColour', ''),
    'install',     coalesce(l ->> 'install', ''),
    'jambW',       coalesce(nullif(l ->> 'jambW', ''), ''),
    'pinStop', '', 'xmlOpen', '', 'xmlLoc', '', 'hQty', '', 'hSize', '', 'hRadius', '',
    'hBackset', '', 'hSide', '', 'handing', '', 'swing', '', 'astragal', 0,
    'fromXml', false, 'fromSheet', false, 'fromJob', true,
    -- the size it arrived at, so the portal shows what the final measure changes
    'asRead', jsonb_build_object(
      'width',  case when (l ->> 'width')  ~ '^\s*\d+(\.\d+)?\s*$' then to_jsonb((l ->> 'width')::numeric)  end,
      'height', case when (l ->> 'height') ~ '^\s*\d+(\.\d+)?\s*$' then to_jsonb((l ->> 'height')::numeric) end),
    'autoReRail', false, 'autoReStile', false,
    'sold', jsonb_strip_nulls(jsonb_build_object(
      'openW',       l -> 'openW',
      'openH',       l -> 'openH',
      'slabW',       l -> 'slabW',
      'slabH',       l -> 'slabH',
      'width',       l -> 'width',
      'height',      l -> 'height',
      'handleType',  l -> 'handleType',
      'handleStyle', l -> 'handleStyle',
      'hwColour',    l -> 'hwColour',
      'jamb',        l -> 'jamb',
      'swing',       l -> 'swing',
      'cond',        l -> 'cond',
      'existing',    l -> 'existing',
      -- Andrew 18 Dec: finger pulls on the middle door of a 3 door bypass,
      -- ticked on the Quotation Utility. Kept with the sold values only:
      -- the dealer portal shows nothing of it (Andrew). Final Measure and
      -- the Cutting screen read it.
      'midPulls',    case when (l ->> 'midPulls') = 'true' then to_jsonb(true) end)))
$$;

create or replace function public.gidc_job_portal_lines(d jsonb)
returns jsonb language plpgsql immutable as $$
declare
  kept jsonb := d -> 'portalLines' -> 'lines';
  lines jsonb;
begin
  if jsonb_typeof(kept) = 'array' and jsonb_array_length(kept) > 0 then
    return jsonb_build_object('from', 'signed', 'lines', kept);
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'opening',     op ->> 'number',
           'location',    op ->> 'location',
           'qty',         case when o -> 'v' ->> 'productType' = 'GDL' then '1' else op ->> 'qty' end,
           'productType', o -> 'v' ->> 'productType',
           'doorType',    o -> 'v' ->> 'doorType',
           'doorStyle',   o -> 'v' ->> 'doorStyle',
           -- the Opening Width column is the measured opening (2.86)
           'width',       coalesce(nullif(op ->> 'openW', ''), op ->> 'width'),
           'height',      op -> 'height',
           'reRail',      o -> 'v' ->> 'reRail',
           'reStile',     o -> 'v' ->> 'reStile',
           'paintColour', o -> 'v' ->> 'paintColour',
           'install',     o -> 'v' ->> 'install',
           'jamb',        o -> 'v' ->> 'jamb',
           'jambW',       op ->> 'jambW',
           'handleType',  o -> 'v' ->> 'handleType',
           'handleStyle', o -> 'v' ->> 'handleStyle',
           'hwColour',    o -> 'v' ->> 'hwColour',
           'openW',       op -> 'openW',
           'openH',       op -> 'openH',
           'swing',       op ->> 'swingDir',
           'cond',        op ->> 'cond',
           'existing',    op ->> 'existingType',
           'midPulls',    coalesce((o -> 'v' ->> 'midPulls')::boolean, false)
                          and o -> 'v' ->> 'doorType' = 'Bypass' and (op ->> 'qty') = '3')
         order by i, k), '[]'::jsonb)
    into lines
    from jsonb_array_elements(coalesce(d -> 'openings', '[]'::jsonb)) with ordinality a(op, i),
         jsonb_array_elements(coalesce(op -> 'options', '[]'::jsonb)) with ordinality b(o, k)
   where coalesce((o ->> 'include')::boolean, false);
  return jsonb_build_object('from', 'openings', 'lines', lines);
end $$;

-- 2. orders already made from a job: the tick from the job, where missing
create or replace function public.gidc_fill_mid_pulls()
returns integer language plpgsql security definer set search_path = public as $$
declare n integer := 0; d record; rows_ jsonb; r jsonb; i integer; hit boolean; changed boolean;
begin
  for d in select o.id, o.form, j.data
             from public.measurement_portal_orders m
             join public.dealer_orders o on o.id = m.order_id
             join public.jobs j on j.id = m.job_id
            where jsonb_typeof(o.form -> 'rows') = 'array' loop
    rows_ := d.form -> 'rows'; changed := false;
    for i in 0 .. jsonb_array_length(rows_) - 1 loop
      r := rows_ -> i;
      continue when (r -> 'sold' ->> 'midPulls') is not null or coalesce(r ->> 'doorType', '') <> 'Bypass';
      select exists (
        select 1 from jsonb_array_elements(coalesce(d.data -> 'openings', '[]'::jsonb)) op,
                      jsonb_array_elements(coalesce(op -> 'options', '[]'::jsonb)) o
         where op ->> 'number' = r ->> 'opening' and (op ->> 'qty') = '3'
           and coalesce((o ->> 'include')::boolean, false)
           and o -> 'v' ->> 'doorType' = 'Bypass'
           and coalesce((o -> 'v' ->> 'midPulls')::boolean, false)) into hit;
      if hit then
        rows_ := jsonb_set(rows_, array[i::text, 'sold'], coalesce(r -> 'sold', '{}'::jsonb) || '{"midPulls": true}'::jsonb);
        changed := true; n := n + 1;
      end if;
    end loop;
    if changed then update public.dealer_orders set form = jsonb_set(form, '{rows}', rows_) where id = d.id; end if;
  end loop;
  return n;
end $$;
revoke all on function public.gidc_fill_mid_pulls() from public, anon, authenticated;
select public.gidc_fill_mid_pulls() as lines_ticked_from_their_job;

-- 4. the Cutting screen: per Access order and opening
create or replace function public.cut_mid_pulls(p_orders integer[])
returns table (access_order_id integer, opening text, mid_pulls boolean)
language sql stable security definer set search_path = public as $$
  select (o.access_order_id::text)::integer, r ->> 'opening',
         case r -> 'final' ->> 'midPulls' when 'yes' then true when 'no' then false
              else coalesce((r -> 'sold' ->> 'midPulls')::boolean, false) end
    from public.dealer_orders o, jsonb_array_elements(coalesce(o.form -> 'rows', '[]'::jsonb)) r
   where public.can_use_cutting()
     and o.access_order_id::text ~ '^\d+$'
     and o.access_order_id::text = any(p_orders::text[])
     and coalesce(r ->> 'doorType', '') ~* 'bypass'
$$;
revoke all on function public.cut_mid_pulls(integer[]) from public, anon;
grant execute on function public.cut_mid_pulls(integer[]) to authenticated;
