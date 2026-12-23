-- Safe to run twice: pack_mark refuses a second On tick for the same row
-- ("Already on the pallet") and changes nothing then.
-- Andrew 23 Dec 2026: the bar code on sheehy1630 opening 2 (Single Swing,
-- bed closet) would not read, so put it on pallet CDC 1126-1 through the
-- Packing screen's own route (pack_mark), signed in as Andrew. It is a hand
-- tick (no sticker number), the same as the screen makes for a door it has
-- no sticker for: the screen pairs this row with Access sticker 13717, which
-- is the double's active leaf, so a sticker tick would record the wrong door.
-- The On pass writes nothing to Access. The Check pass is left alone.
select set_config('request.jwt.claims',
         '{"sub":"9b86d711-41a1-48f8-aa7f-47e27799512e","role":"authenticated"}', true),
       set_config('request.jwt.claim.sub', '9b86d711-41a1-48f8-aa7f-47e27799512e', true);
select public.pack_mark(
         '9de56c8f-cccd-4752-9763-ffe9bbea86c1'::uuid,   -- pallet CDC 1126-1
         'on',
         'f5bc230a-d8c6-4a70-bcb9-7999e54ce572:1:',       -- sheehy1630, packing list line 2 (opening 2)
         'f5bc230a-d8c6-4a70-bcb9-7999e54ce572'::uuid,    -- the sheehy1630 order
         null, null, false) as result;
