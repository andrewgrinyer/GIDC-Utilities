-- READ ONLY check. SAFE TO RUN TWICE (changes nothing).
-- Andrew 23 Dec 2026: what the Pick Hardware scans got back from barcodelookup.
select json_build_object(
  'lookups', (select coalesce(json_agg(json_build_object('code', code, 'found', found, 'title', title, 'brand', brand, 'mpn', mpn,
                'category', category, 'photo', photo_url is not null, 'at', looked_up_at,
                'raw_head', left(raw::text, 600)) order by looked_up_at desc), '[]') from public.hw_lookups),
  'scans', (select coalesce(json_agg(to_jsonb(s) order by s.made_at desc), '[]') from (select * from public.hw_pick_scans order by 1 desc limit 40) s),
  'codes', (select coalesce(json_agg(to_jsonb(c) - 'taught_by'), '[]') from public.hw_codes c)
)::text as out;
