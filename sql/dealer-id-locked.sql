-- =====================================================================
--  GIDC  ·  Dealer ID locked to the placing dealer's code  (20 Dec 2026)
--  Safe to run twice.
--
--  Andrew 20 Dec: "hard code the dealer ID into that field and not let
--  them do that" (an SFD order came in with "Dilorenzo" typed as the
--  Dealer ID, so Accept the Order could not find SFD's address).
--  dealer_orders.customer_name (the Dealer ID box) is set from the
--  dealer's own code on every insert and update, whatever was sent.
--  Then the one open order typed wrong (Marni, SFD) is put right.
-- =====================================================================

create or replace function public.dealer_orders_dealer_id_lock()
returns trigger language plpgsql security definer set search_path = public as $$
declare code text;
begin
  select upper(trim(d.slug)) into code from public.dealers d where d.id = new.dealer_id;
  if coalesce(code, '') <> '' then new.customer_name := code; end if;
  return new;
end $$;

drop trigger if exists dealer_orders_dealer_id_lock on public.dealer_orders;
create trigger dealer_orders_dealer_id_lock
  before insert or update of customer_name, dealer_id on public.dealer_orders
  for each row execute function public.dealer_orders_dealer_id_lock();

-- the open order typed wrong (Marni, SFD, under review); the trigger sets SFD
update public.dealer_orders set customer_name = customer_name
 where id = '3a13e133-e5cd-4053-92a6-cf45dcb1c3a1';
