-- Read only check, safe to run twice: changes nothing.
-- Masonite S/O after the install: ticked styles, and two unit prices.
select (select string_agg(distinct style, ', ') from public.wholesale_prices where special_order) as ticked,
       public.gidc_unit_price('Lincoln Park', '1.375 Hollow', 'Single Swing', 80) as lincoln_park_hollow_unit,
       public.gidc_unit_price('Kingston', '1.375 Hollow', 'Single Swing', 80) as kingston_hollow_unit;
