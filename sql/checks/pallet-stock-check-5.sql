-- Read only check, safe to run twice: changes nothing. Is the new supply_pallet_use live?
select position('first_packed' in pg_get_functiondef('public.supply_pallet_use(date)'::regprocedure)) > 0 as new_function_live;
