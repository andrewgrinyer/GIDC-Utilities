-- READ ONLY, safe to run twice. Exact stock (22 Dec 2026): the supply schedule as compact rows [order, uses, spec, need_on, amount, cuts] (no names).
select (select jsonb_agg(jsonb_build_array(access_order_id, uses, spec, need_on, amount, cuts) order by need_on) from supply_schedule)::text as dump;
