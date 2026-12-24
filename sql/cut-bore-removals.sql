-- =====================================================================
--  GIDC · Remove Handle Bore request (Cutting screen, 20 Dec 2026)
--
--  SAFE TO RUN TWICE. Every table, function and policy is created with
--  "if not exists" or "create or replace", or dropped first.
--
--  Andrew, 20 Dec 2026: a Remove Handle Bore button on the Cutting screen.
--  It asks the person for a reason and emails Andrew, Ashley and Brendan
--  for the request. The door is then marked on screen ("Handle Bore
--  Removal Request Sent") every time it is loaded, until somebody presses
--  Updated Cut File Received to confirm the new cut file came back. The
--  drawing does not change.
--
--  WHAT IS HERE
--    cut_bore_removals    one row per request: the door (a copy of the
--                         Access line as the screen had it), the reason,
--                         who asked and when, and where it is at.
--    cut_bore_request()   the screen asks for a handle bore removal.
--    cut_bore_received()  the updated cut file came back: the mark goes.
--    cut_bore_cancel()    taken back (pressed by mistake).
--    cut_bore_emailed()   the cut-bore-alert edge function stamps a row
--                         once the email went (never sent twice).
--
--  Nothing here writes Access or the drawings.
--  Needs sql/cutting.sql first (can_use_cutting, cut_orders, cut_state).
-- =====================================================================

create table if not exists public.cut_bore_removals (
  id              bigserial primary key,
  access_order_id integer not null,
  door_order_id   integer not null,
  panel_id        integer not null,
  order_no        text,
  client          text,
  opening         text,
  position        text,
  door            jsonb not null default '{}'::jsonb,  -- the Access line as the screen had it
  reason          text not null,
  asked_by        uuid default auth.uid(),
  asked_name      text,
  asked_at        timestamptz not null default now(),
  state           text not null default 'sent',        -- sent, received (updated cut file in), cancelled
  emailed_at      timestamptz,
  email_note      text,
  received_at     timestamptz,
  received_name   text,
  cancelled_at    timestamptz
);
alter table public.cut_bore_removals drop constraint if exists cut_bore_removals_state_ok;
alter table public.cut_bore_removals add constraint cut_bore_removals_state_ok check (state in ('sent','received','cancelled'));
create index if not exists cut_bore_removals_panel on public.cut_bore_removals (panel_id);

alter table public.cut_bore_removals enable row level security;
drop policy if exists cut_bore_removals_read on public.cut_bore_removals;
create policy cut_bore_removals_read on public.cut_bore_removals for select to authenticated using (public.can_use_cutting());
revoke insert, update, delete on public.cut_bore_removals from anon, authenticated;
grant select on public.cut_bore_removals to authenticated;

-- every open Cutting screen redraws when a request comes or goes
create or replace function public.cut_bore_bump()
returns void language sql security definer set search_path = public as $$
  update cut_state set revision = revision + 1, changed_at = now() where id = 1;
$$;
revoke all on function public.cut_bore_bump() from public, anon, authenticated;

-- the screen asks for a handle bore removal (by the door's Access DoorOrderPanelID)
create or replace function public.cut_bore_request(p_panel integer, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  o record; l jsonb; p jsonb; f_order record; f_line jsonb; f_panel jsonb; nm text; new_id bigint;
begin
  if not public.can_use_cutting() then raise exception 'Not allowed'; end if;
  if coalesce(btrim(p_reason), '') = '' then return jsonb_build_object('ok', false, 'message', 'Type the reason'); end if;
  for o in select * from cut_orders loop
    for l in select x from jsonb_array_elements(o.lines) x loop
      for p in select y from jsonb_array_elements(coalesce(l->'panels', '[]'::jsonb)) y loop
        if (p->>'id')::int = p_panel then f_order := o; f_line := l; f_panel := p; end if;
      end loop;
    end loop;
  end loop;
  if f_panel is null then return jsonb_build_object('ok', false, 'message', 'That door is not on the cut schedule'); end if;
  if exists (select 1 from cut_bore_removals where panel_id = p_panel and state = 'sent') then
    return jsonb_build_object('ok', false, 'message', 'A handle bore removal is already requested for that door');
  end if;
  select coalesce(nullif(btrim(pr.name), ''), pr.email) into nm from profiles pr where pr.id = auth.uid();
  insert into cut_bore_removals (access_order_id, door_order_id, panel_id, order_no, client, opening, position, door, reason, asked_name)
  values (f_order.access_order_id, (f_line->>'id')::int, p_panel, f_order.order_no, f_order.client,
          f_line->>'opening', f_panel->>'position', f_line - 'panels' || jsonb_build_object('panel', f_panel),
          left(btrim(p_reason), 500), nm)
  returning id into new_id;
  perform cut_bore_bump();
  return jsonb_build_object('ok', true, 'id', new_id,
    'message', 'Handle bore removal requested for door ' || coalesce(f_line->>'opening', '') || ' ' || coalesce(f_panel->>'position', ''));
end $$;
revoke all on function public.cut_bore_request(integer, text) from public, anon;
grant execute on function public.cut_bore_request(integer, text) to authenticated;

create or replace function public.cut_bore_received(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare nm text;
begin
  if not public.can_use_cutting() then raise exception 'Not allowed'; end if;
  select coalesce(nullif(btrim(pr.name), ''), pr.email) into nm from profiles pr where pr.id = auth.uid();
  update cut_bore_removals set state = 'received', received_at = now(), received_name = nm where id = p_id and state = 'sent';
  if not found then return jsonb_build_object('ok', false, 'message', 'Nothing open to mark received'); end if;
  perform cut_bore_bump();
  return jsonb_build_object('ok', true, 'message', 'Updated cut file received');
end $$;
revoke all on function public.cut_bore_received(bigint) from public, anon;
grant execute on function public.cut_bore_received(bigint) to authenticated;

create or replace function public.cut_bore_cancel(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.can_use_cutting() then raise exception 'Not allowed'; end if;
  update cut_bore_removals set state = 'cancelled', cancelled_at = now() where id = p_id and state = 'sent';
  if not found then return jsonb_build_object('ok', false, 'message', 'Nothing to take back'); end if;
  perform cut_bore_bump();
  return jsonb_build_object('ok', true, 'message', 'Handle bore request taken back');
end $$;
revoke all on function public.cut_bore_cancel(bigint) from public, anon;
grant execute on function public.cut_bore_cancel(bigint) to authenticated;

-- the edge function, as the caller, stamps the email once it went
create or replace function public.cut_bore_emailed(p_id bigint, p_note text default null)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if not public.can_use_cutting() then raise exception 'Not allowed'; end if;
  update cut_bore_removals set emailed_at = now(), email_note = p_note where id = p_id and emailed_at is null;
  return found;
end $$;
revoke all on function public.cut_bore_emailed(bigint, text) from public, anon;
grant execute on function public.cut_bore_emailed(bigint, text) to authenticated;
