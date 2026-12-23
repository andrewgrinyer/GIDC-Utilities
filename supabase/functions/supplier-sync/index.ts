// Supabase Edge Function: supplier-sync   (Supplier Door Orders, Tools 3.83, 22 Dec 2026)
//
// Only the server program powershell/gidc-supplier-sync.ps1 calls this, with
// the x-gidc-key header (KPI_IMPORT_KEY, like the other syncs). Needs
// sql/supplier-orders.sql. Verify JWT OFF (the server has no login).
//
//     { "action": "heartbeat" }
//     { "action": "load", "orders": [ ... ] }      every Access door order, all or nothing
//     { "action": "load", "kind": "gdl", "orders": [ ... ] }   every Access order with GDL lines
//                                                  (Concept SGA, 22 Dec 2026), then sup_gdl_link
//     { "action": "moves" }                        approved date moves waiting for Access
//     { "action": "done", "id": 1, "ok": true, "before": {...}, "error": null }
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-gidc-key",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });
const MAX_ORDERS = 5000;

function sameSecret(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL") ?? "";
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const secret = Deno.env.get("KPI_IMPORT_KEY") ?? "";
    if (!url || !service) return json({ error: "This function cannot see its own environment." }, 500);
    if (!secret) return json({ error: "No import key is set up yet. Add KPI_IMPORT_KEY under Edge Functions, Secrets." }, 400);
    if (!sameSecret(req.headers.get("x-gidc-key") ?? "", secret)) return json({ error: "Not allowed" }, 401);
    let b: Record<string, unknown>;
    try { b = await req.json(); } catch { return json({ error: "Bad request" }, 400); }
    const action = String(b.action ?? "");
    let fn = "", args: Record<string, unknown> = {};
    const kind = b.kind == null ? "doors" : String(b.kind);
    if (!["doors", "gdl", "handles"].includes(kind)) return json({ error: "Unknown kind" }, 400);
    if (action === "heartbeat") { fn = "sup_access_load"; args = { p_orders: null, p_kind: kind }; }
    else if (action === "load") {
      if (!Array.isArray(b.orders)) return json({ error: "orders must be a list" }, 400);
      if (b.orders.length > MAX_ORDERS) return json({ error: `At most ${MAX_ORDERS} orders` }, 413);
      fn = "sup_access_load"; args = { p_orders: b.orders, p_kind: kind };
    } else if (action === "moves") { fn = "sup_moves_queued"; }
    else if (action === "done") {
      const id = Number(b.id);
      if (!Number.isInteger(id) || id <= 0) return json({ error: "id needed" }, 400);
      fn = "sup_move_done";
      args = { p_id: id, p_ok: b.ok === true, p_before: b.before ?? null, p_error: b.error == null ? null : String(b.error).slice(0, 500) };
    } else return json({ error: "Unknown action" }, 400);
    const stop = new AbortController();
    const t = setTimeout(() => stop.abort(), 25000);
    try {
      const r = await fetch(`${url}/rest/v1/rpc/${fn}`, {
        method: "POST", signal: stop.signal,
        headers: { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "application/json" },
        body: JSON.stringify(args),
      });
      const text = await r.text();
      if (!r.ok) return json({ error: `${fn} refused: ${text.slice(0, 300)}` }, 502);
      const out = text ? JSON.parse(text) : { ok: true };
      // GDL: the Concept SGA order rows (SGA order number, date ordered, first delivery date)
      if (action === "load" && kind === "gdl") {
        const r2 = await fetch(`${url}/rest/v1/rpc/sup_gdl_link`, {
          method: "POST", signal: stop.signal,
          headers: { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "application/json" },
          body: JSON.stringify({ p_orders: b.orders }),
        });
        const t2 = await r2.text();
        if (!r2.ok) return json({ error: `sup_gdl_link refused: ${t2.slice(0, 300)}` }, 502);
        return json({ ...out, link: t2 ? JSON.parse(t2) : null });
      }
      return json(out);
    } finally { clearTimeout(t); }
  } catch (e) {
    return json({ error: String((e as Error)?.message ?? e) }, 500);
  }
});
