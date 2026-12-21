-- Read only check, safe to run twice: changes nothing.
-- 22 inch 6/8 mirror S/O after the install (21 Dec 2026).
select (select string_agg(style || ' ' || size_key, ', ') from public.wholesale_prices where so_widths is not null) as rows_with_so_widths,
  public.gidc_order_total('{"rows":[{"doorStyle":"1 Lite Mirror","productType":"1.375 Solid","doorType":"Single Swing","qty":1,"width":22,"height":80}]}') as mirror22_total,
  public.gidc_order_total('{"rows":[{"doorStyle":"1 Lite Mirror","productType":"1.375 Solid","doorType":"Single Swing","qty":1,"width":24,"height":80}]}') as mirror24_total,
  public.gidc_order_total('{"rows":[{"doorStyle":"1 Lite Mirror","productType":"1.375 Solid","doorType":"Single Swing","qty":1,"width":22,"height":84}]}') as mirror22_70_total;
