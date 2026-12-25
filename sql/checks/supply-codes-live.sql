-- READ ONLY. Bar codes saved on Order Supplies items (Tools 3.136).
select s.category, s.shop_name, c.digits, c.pack_qty, c.photo_url is not null as photo, c.by_name, c.made_at
from public.supply_codes c join public.supply_items s on s.id = c.item_id order by c.made_at desc limit 50;
