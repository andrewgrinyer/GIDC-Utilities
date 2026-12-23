-- READ ONLY: the door lines the tracker holds for a few sample orders. Safe to run twice: it only reads.
select jsonb_object_agg(po, lines) as result from public.sup_access where po in ('JOOSUB 3366', 'CLE RICKLES 27', 'SFD ERDMAN 8764', 'CDC BIGUS 1850');
