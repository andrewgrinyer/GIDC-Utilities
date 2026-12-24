-- Supplier Door Orders: Andrew's Order Updates sheet as of 22 Dec 2026 (64 rows).
-- SAFE TO RUN TWICE: a sales order already in sup_orders is left alone.
-- Needs sql/supplier-orders.sql first. Run only with Andrew's okay.
--
-- Fixed on load (Andrew's sheet typos): LAROCHE 13 want date 2026-01-04 read
-- as 2027-01-04; CDC BIGUS 1850 date ordered "12/14/206" read as 2026-12-14;
-- "Guertin" is GUERTIN 21 (Access order 5081). TBD want dates load blank.
-- The sheet's dates count as already approved: they are what the office had
-- agreed with Elmira. The first one is the Supplier Confirmed Date, the
-- "Updated" column becomes the Supplier Revised Date. Delivered orders were
-- taken off the sheet on purpose (Andrew 22 Dec).
do $$
declare x record; oid bigint; added int := 0;
begin
  for x in select * from (values
  ('32492', '2026-07-24', 'LAFLEUR 1673', '2026-09-16', '2026-11-30', null, 'Ready To Ship'),
  ('34195', '2026-10-13', 'SFD KELLY 611', '2026-11-26', '2026-12-10', '2026-11-16', 'Ready To Ship'),
  ('34823', '2026-11-06', 'GILL 98', '2026-12-09', null, '2027-01-04', 'Ready To Ship'),
  ('34838', '2026-11-09', 'SFD ROACH 7615', '2026-12-09', null, '2026-12-10', 'Ready To Ship'),
  ('35041', '2026-11-16', 'CDC HANSON 1825', '2026-12-16', null, '2026-12-17', 'Ready To Ship'),
  ('35042', '2026-11-16', 'CDC LEBOYER 1492', '2026-12-23', null, '2026-12-17', 'Delayed'),
  ('35058', '2026-11-16', 'CDC MIMMS REMAKE3 1614', '2026-11-18', null, '2026-11-23', 'Ready To Ship'),
  ('35059', '2026-11-16', 'CDC SUPERFINE 744', '2026-11-18', null, '2026-11-23', 'Ready To Ship'),
  ('35060', '2026-11-16', 'CDC MINETOS 1804', '2026-11-18', null, '2026-11-23', 'Ready To Ship'),
  ('35061', '2026-11-16', 'CDC BLAKEY 179', '2026-11-19', null, '2026-11-23', 'Ready To Ship'),
  ('35062', '2026-11-16', 'CDC SWASEY 1842', '2026-11-19', null, '2026-11-23', 'Ready To Ship'),
  ('35063', '2026-11-16', 'CDC BRUTZKUS 8704', '2026-11-18', null, '2026-11-23', 'Ready To Ship'),
  ('35064', '2026-11-16', 'CDC SHEFFIELD 3144', '2026-11-18', null, '2026-11-23', 'Ready To Ship'),
  ('35066', '2026-11-16', 'TURNER 556', '2026-11-18', null, '2026-11-26', 'Ready To Ship'),
  ('35068', '2026-11-16', 'MCIVER 1143', '2026-12-23', '2027-01-13', '2026-11-26', 'Ready To Ship'),
  ('35162', '2026-11-19', 'SFD ERDMAN 8764', '2026-12-23', null, null, 'On Track'),
  ('35302', '2026-11-25', 'CDC SILVER 985', '2026-12-23', '2027-01-06', '2027-01-04', null),
  ('35321', '2026-11-25', 'CDC BINSFELD 1713', '2026-12-23', null, '2027-01-04', null),
  ('35322', '2026-11-25', 'CDC KIDD 115', '2026-11-30', null, '2026-12-03', 'Ready To Ship'),
  ('35323', '2026-11-25', 'CDC OSHEA 225', '2026-12-02', null, '2027-01-04', 'Ready To Ship'),
  ('35325', '2026-11-25', 'CDC WALLS 513', '2027-01-06', null, '2027-01-04', null),
  ('35334', '2026-11-25', 'CIN WINKELBACH 3663', '2026-12-02', '2027-01-06', '2026-12-03', null),
  ('35335', '2026-11-25', 'CIN CARON 7060', '2027-01-06', null, '2026-12-03', null),
  ('35351', '2026-11-26', 'OZDEMIR 17', '2027-01-14', null, '2027-01-04', null),
  ('35356', '2026-11-26', 'LAROCHE 13', '2027-01-06', null, '2027-01-04', null),
  ('35358', '2026-11-26', 'TITTEL 2111', '2026-12-23', null, '2027-01-04', null),
  ('35360', '2026-11-26', 'STEFFAN 410', 'In Stock', null, '2026-12-03', 'Ready To Ship'),
  ('35365', '2026-11-26', 'LAMACA 64', '2027-01-14', null, '2027-01-11', null),
  ('35411', '2026-11-27', 'SHP00001', '2026-12-03', null, '2026-12-03', 'Ready To Ship'),
  ('35450', '2026-11-27', 'CIN BROOKBANK 1219', '2026-12-23', null, '2026-12-14', null),
  ('35512', '2026-12-02', 'CDC MCDEVITT 333', '2027-01-11', null, '2027-01-07', null),
  ('35594', '2026-12-06', 'DEL BONO 1701', 'In Stock', null, '2026-12-14', null),
  ('35595', '2026-12-06', 'THOMPSON 3600', '2026-12-10', null, '2027-01-07', 'Ready To Ship'),
  ('35618', '2026-12-07', 'MACDONALD 364', 'TBD', null, null, null),
  ('35622', '2026-12-07', 'GUERTIN 21', 'In Stock', null, '2026-12-14', 'Ready To Ship'),
  ('35638', '2026-12-07', 'CDC KELLER 144', '2027-01-06', null, '2027-01-07', null),
  ('35640', '2026-12-07', 'CIN FRONCZEK 3044', '2027-01-06', null, '2027-01-07', null),
  ('35641', '2026-12-07', 'CIN KIRCHGESSNER 7240', '2027-01-06', null, '2027-01-07', null),
  ('35711', '2026-12-10', 'KENDALL 15', 'TBD', null, '2026-12-17', null),
  ('35720', '2026-12-10', 'CDC NAYAK 57', '2027-01-20', null, '2027-01-11', null),
  ('35721', '2026-12-10', 'CDC SIEGEL 1114', '2027-01-20', null, '2027-01-14', null),
  ('35725', '2026-12-10', 'DRAKE 39', 'In Stock', null, '2027-01-04', 'Ready To Ship'),
  ('35726', '2026-12-10', 'DRAKE 39', '2026-12-14', null, '2027-01-04', 'Ready To Ship'),
  ('35728', '2026-12-10', 'SITAL 716', '2026-12-14', null, '2027-01-14', 'Ready To Ship'),
  ('35730', '2026-12-10', 'STARRS 374', '2027-01-20', null, '2027-01-07', null),
  ('35731', '2026-12-10', 'CDC PULVIRENTI 550', '2027-01-07', null, '2027-01-18', null),
  ('35732', '2026-12-10', 'CDC PASAYE 1466', '2027-01-13', null, '2027-01-14', null),
  ('35735', '2026-12-10', 'ASHNAEI 51', 'TBD', null, '2027-01-18', 'Ready To Ship'),
  ('35736', '2026-12-10', 'ASHNAEI 51', '2027-01-13', null, '2027-01-18', null),
  ('35737', '2026-12-10', 'HECTOR 1425', '2027-01-13', null, '2027-01-14', null),
  ('35739', '2026-12-10', 'CDC PEARSON 2524', '2026-12-16', null, '2027-01-07', 'Ready To Ship'),
  ('35754', '2026-12-10', 'ROY 587', '2026-12-17', null, '2027-01-04', 'Ready To Ship'),
  ('35755', '2026-12-10', 'TAWS 17378', '2027-02-04', null, '2027-01-18', null),
  ('35792', '2026-12-14', 'CIN MAYER 9996', 'In Stock', null, '2026-12-21', 'Ready To Ship'),
  ('35793', '2026-12-14', 'CIN HOSKINS 833', 'In Stock', null, '2026-12-21', 'Ready To Ship'),
  ('35794', '2026-12-14', 'CIN WOO 250', 'In Stock', null, '2026-12-21', 'Ready To Ship'),
  ('35796', '2026-12-14', 'CDC BIGUS 1850', '2027-01-20', null, '2027-01-14', null),
  ('35833', '2026-12-14', 'CIN GLOSSNER 7858', '2027-02-03', null, null, null),
  ('35891', '2026-12-16', 'COLQUHOUN 20', '2026-12-23', null, '2026-12-24', null),
  ('35893', '2026-12-16', 'CASTONGUAY 2167', 'TBD', null, '2027-01-18', null),
  ('35894', '2026-12-16', 'MCTAVISH 232', '2026-12-21', null, '2027-01-07', 'Ready To Ship'),
  ('35896', '2026-12-16', 'APPLEBY 329', 'TBD', null, '2027-01-21', null),
  ('35897', '2026-12-16', 'APPLEBY 329', 'TBD', null, '2027-01-21', null),
  ('35985', '2026-12-21', 'SUPPA 21', 'TBD', null, null, null)
  ) as t(so, ordered, po, confirmed, revised, want, shipping) loop
    if exists (select 1 from public.sup_orders where vendor = 'Elmira' and sales_order = x.so) then continue; end if;
    insert into public.sup_orders (vendor, po, sales_order, date_ordered, initial_want, shipping, source, created_by)
    values ('Elmira', x.po, x.so, x.ordered::date, x.want::date, x.shipping, 'sheet', 'Order Updates sheet 22 Dec 2026')
    returning id into oid;
    if x.confirmed is not null then
      insert into public.sup_dates (sup_order, value, value_text, entered_as, entered_name, entered_at, status, decided_name, decided_at, decision_note)
      values (oid, case when x.confirmed ~ '^\d{4}-\d\d-\d\d$' then x.confirmed::date end,
              case when x.confirmed in ('In Stock','TBD') then x.confirmed end,
              'sheet', 'Order Updates sheet', now() - interval '1 second', 'approved', 'Order Updates sheet', now(), 'From the sheet');
    end if;
    if x.revised is not null then
      insert into public.sup_dates (sup_order, value, entered_as, entered_name, status, decided_name, decided_at, decision_note)
      values (oid, x.revised::date, 'sheet', 'Order Updates sheet', 'approved', 'Order Updates sheet', now(), 'From the sheet');
    end if;
    added := added + 1;
  end loop;
  raise notice 'Order Updates sheet: % sales orders added', added;
end $$;
