-- Read only check, safe to run twice: changes nothing. Valance and pine items in the materials tool (Andrew 20 Dec: small and large are defined there).
select shop_name, supplier_item, unit, uses, per_unit from public.supply_items
 where shop_name ilike '%valance%' or shop_name ilike '%pine%' or shop_name ilike '%strip%' or shop_name ilike '%2x4%' or shop_name ilike '%2 x 4%'
 order by sort, shop_name;
