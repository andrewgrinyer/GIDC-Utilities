// Supabase Edge Function: production-board-sync
//
// The door the always on server program (gidc-production-board-sync.ps1)
// pushes the live production board through: the Cut, Prime, Paint and
// Packaging schedules from Access, with how many doors have reached each
// step, and the truck appointments (installs and revisits). Built like
// paint-sync: one secret, plain HTTP, no imports.
//
// Deploy:  Supabase dashboard, Edge Functions, Deploy a new function, Via
//          Editor, named exactly production-board-sync. Paste this in,
//          turn Verify JWT OFF (the server sends its own key), and deploy.
//          Needs sql/production-board.sql run first.
//
// Secrets it reads, under Edge Functions, Secrets:
//   KPI_IMPORT_KEY   the same one the KPI import, dealer sync and paint
//                    sync already use. Nothing new to add.
//
// WHAT IT ACCEPTS
//   POST, headers apikey + Authorization (publishable key) and x-gidc-key,
//   and either a heartbeat:   { "heartbeat": true }
//   or a whole snapshot:      { "from": "2026-12-14", "to": "2026-12-27",
//                               "trucks": ["GMC 1","GMC 2","Ford","Muffin"],
//                               "lines": [ ... ], "installs": [ ... ] }
//   The server sends a snapshot only when something in Access changed,
//   and a heartbeat every few minutes otherwise, so the TV can tell the
//   difference between "nothing changed" and "the server stopped".
//
// WHAT IT DOES
//   Checks every line, then hands the lot to production_board_load() in
//   one call, which replaces everything from "from" to "to", all or
//   nothing, and moves the revision number the TV watches.

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-gidc-key",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json" },
  });

const DEADLINE_MS = 25000;
const MAX_LINES = 5000;
const DAY = /^\d{4}-\d{2}-\d{2}$/;

async function call(what: string, url: string, init: RequestInit, ms = DEADLINE_MS) {
  const started = Date.now();
  const stop = new AbortController();
  const timer = setTimeout(() => stop.abort(), ms);
  try {
    const r = await fetch(url, { ...init, signal: stop.signal });
    console.log(`${what}: ${r.status} in ${Date.now() - started}ms`);
    return r;
  } catch (e) {
    const how = (e as Error)?.name === "AbortError"
      ? `gave up after ${ms}ms`
      : `failed: ${(e as Error)?.message ?? e}`;
    console.log(`${what}: ${how} (${Date.now() - started}ms)`);
    throw new Error(`${what} ${how}`);
  } finally {
    clearTimeout(timer);
  }
}

function sameSecret(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

const STAMP = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2})?$/;
const STEPS = new Set(["cut", "prime", "paint", "package"]);
const txt = (v: unknown, n: number) => v == null ? null : String(v).trim().slice(0, n);
const num = (v: unknown) => { const x = Number(v); return Number.isFinite(x) ? x : NaN; };

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL") ?? "";
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const secret = Deno.env.get("KPI_IMPORT_KEY") ?? "";
    if (!url || !service)
      return json({ error: "This function cannot see its own environment. " +
        "Those are set by Supabase, so it may need deploying again." }, 500);
    if (!secret)
      return json({ error: "No import key is set up yet. Add KPI_IMPORT_KEY " +
        "under Edge Functions, Secrets." }, 400);
    const given = req.headers.get("x-gidc-key") ?? "";
    if (!given || !sameSecret(given, secret)) {
      console.log("refused: wrong or missing x-gidc-key");
      return json({ error: "Not allowed" }, 401);
    }

    let b: Record<string, unknown>;
    try { b = await req.json(); } catch { return json({ error: "Bad request" }, 400); }
    const asAdmin = { apikey: service, Authorization: `Bearer ${service}`,
                      "Content-Type": "application/json" };
    const rpc = (args: unknown) => call("load", `${url}/rest/v1/rpc/production_board_load`,
      { method: "POST", headers: asAdmin, body: JSON.stringify(args) });

    if (b.heartbeat === true) {
      const r = await rpc({ p_lines: null, p_installs: null, p_from: null, p_to: null });
      if (!r.ok) return json({ error: "Heartbeat refused", detail: await r.text() }, 500);
      return json({ heartbeat: true });
    }

    const from = String(b.from ?? ""), to = String(b.to ?? "");
    if (!DAY.test(from) || !DAY.test(to) || to < from) return json({ error: "from and to must be dates" }, 400);
    const lines = Array.isArray(b.lines) ? b.lines as Record<string, unknown>[] : null;
    const installs = Array.isArray(b.installs) ? b.installs as Record<string, unknown>[] : null;
    if (!lines || !installs) return json({ error: "lines and installs must both be lists" }, 400);
    if (lines.length > MAX_LINES || installs.length > MAX_LINES)
      return json({ error: `Too many lines in one go. Send at most ${MAX_LINES}.` }, 413);

    /* A line that does not make sense is dropped and named, never guessed
       at, so a typo in Access shows up in the server log by order number. */
    const dropped: string[] = [];
    const goodLines: Record<string, unknown>[] = [];
    for (const l of lines) {
      const id = num(l.order_id), step = String(l.step ?? ""), day = String(l.day ?? "").slice(0, 10);
      const panels = num(l.panels), doors = num(l.doors), done = num(l.doors_done);
      if (!Number.isInteger(id) || id <= 0) { dropped.push(`line order_id ${l.order_id}`); continue; }
      if (!STEPS.has(step)) { dropped.push(`order ${id}: step ${step}`); continue; }
      if (!DAY.test(day) || day < from || day > to) { dropped.push(`order ${id}: day ${day}`); continue; }
      if (!(panels >= 0 && panels < 10000) || !(doors >= 0 && doors < 10000) || !(done >= 0 && done <= doors)) {
        dropped.push(`order ${id}: counts ${l.panels}/${l.doors}/${l.doors_done}`); continue;
      }
      const colour = txt(l.colour, 120) ?? "";
      goodLines.push({
        line_key: `${step}|${id}|${colour.toLowerCase()}|${(txt(l.colour_code, 60) ?? "").toLowerCase()}`,
        step, day, order_id: id, order_no: txt(l.order_no, 40), client: txt(l.client, 160),
        sales_date: DAY.test(String(l.sales_date ?? "").slice(0, 10)) ? String(l.sales_date).slice(0, 10) : null,
        colour, colour_code: txt(l.colour_code, 60), panels, doors, doors_done: done,
        order_status: txt(l.order_status, 60),
        install_date: DAY.test(String(l.install_date ?? "").slice(0, 10)) ? String(l.install_date).slice(0, 10) : null,
        order_doors: num(l.order_doors) >= 0 ? num(l.order_doors) : null,
        doors_ready: num(l.doors_ready) >= 0 ? num(l.doors_ready) : null,
      });
    }
    /* Two lines for the same step, order and colour are added together,
       which is what the paper schedule does. */
    const merged = new Map<string, Record<string, unknown>>();
    for (const l of goodLines) {
      const k = String(l.line_key), had = merged.get(k);
      if (!had) { merged.set(k, l); continue; }
      had.panels = Number(had.panels) + Number(l.panels);
      had.doors = Number(had.doors) + Number(l.doors);
      had.doors_done = Number(had.doors_done) + Number(l.doors_done);
    }

    const goodInstalls: Record<string, unknown>[] = [];
    for (const a of installs) {
      const id = num(a.appt_id), at = String(a.starts_at ?? "").slice(0, 19);
      if (!Number.isInteger(id) || id <= 0) { dropped.push(`appointment ${a.appt_id}`); continue; }
      if (!STAMP.test(at) || at.slice(0, 10) < from || at.slice(0, 10) > to) { dropped.push(`appointment ${id}: time ${at}`); continue; }
      const truck = txt(a.truck, 40);
      if (!truck) { dropped.push(`appointment ${id}: no truck`); continue; }
      const mins = num(a.minutes), oid = num(a.order_id), doors = num(a.doors);
      goodInstalls.push({
        appt_id: id, truck, kind: txt(a.kind, 20), starts_at: at,
        minutes: Number.isInteger(mins) && mins >= 0 && mins < 10000 ? mins : null,
        order_id: Number.isInteger(oid) && oid > 0 ? oid : null, order_no: txt(a.order_no, 40),
        client: txt(a.client, 160), town: txt(a.town, 80), what: txt(a.what, 200),
        team: txt(a.team, 200), order_status: txt(a.order_status, 60),
        doors_ready: a.doors_ready == null ? null : num(a.doors_ready) >= 0 ? num(a.doors_ready) : null,
        order_doors: a.order_doors == null ? null : num(a.order_doors) >= 0 ? num(a.order_doors) : null, doors: doors >= 0 && doors < 10000 ? doors : null,
      });
    }
    const trucks = Array.isArray(b.trucks) ? (b.trucks as unknown[]).map((t) => txt(t, 40)).filter(Boolean) : null;

    const ran = await rpc({ p_lines: [...merged.values()], p_installs: goodInstalls,
                            p_from: from, p_to: to, p_trucks: trucks });
    if (!ran.ok) return json({ error: "The board would not load", detail: await ran.text() }, 500);
    return json({ sent: lines.length + installs.length, ...(await ran.json()),
                  dropped: dropped.length ? dropped : undefined });
  } catch (e) {
    console.log("failed:", (e as Error)?.message ?? e);
    return json({ error: (e as Error)?.message ?? "Something went wrong" }, 500);
  }
});
