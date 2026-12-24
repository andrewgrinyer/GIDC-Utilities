-- READ ONLY. Hinge bar codes saved so far, and how many have a photo.
select json_build_object('hinge_codes', (select count(*) from public.hw_codes where kind = 'hinge'),
  'with_photo', (select count(*) from public.hw_codes where kind = 'hinge' and photo_url is not null),
  'rows', (select json_agg(json_build_object('code', code, 'item', item, 'colour', colour, 'photo', photo_url is not null, 'by', taught_name)) from public.hw_codes where kind = 'hinge')) as result;
