// Supabase Edge Function: order-list-sync   (Tools 3.129, 23 Dec 2026)
//
// Andrew, 23 Dec 2026: "the order board needs to have all orders, doors,
// gdl's and closets...just not show the dealer orders". The server program
// powershell/gidc-order-list-sync.ps1 reads Access (read only) and sends every
// retail order of the last 24 months here; dealer orders as their id only.
// Only the server calls this, with the x-gidc-key header (KPI_IMPORT_KEY,
// like the other syncs). Needs sql/order-page.sql (6b).
//
//     { "action": "heartbeat" }
//     { "action": "load", "orders": [ ... ] }    every order, all or nothing
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-gidc-key",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });
const MAX_ORDERS = 20000;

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
    let orders: unknown = null;
    if (action === "load") {
      if (!Array.isArray(b.orders)) return json({ error: "orders must be a list" }, 400);
      if (b.orders.length > MAX_ORDERS) return json({ error: `At most ${MAX_ORDERS} orders` }, 413);
      orders = b.orders;
    } else if (action !== "heartbeat") return json({ error: "Unknown action" }, 400);
    const stop = new AbortController();
    const t = setTimeout(() => stop.abort(), 25000);
    try {
      const r = await fetch(`${url}/rest/v1/rpc/order_list_load`, {
        method: "POST", signal: stop.signal,
        headers: { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "application/json" },
        body: JSON.stringify({ p_orders: orders }),
      });
      const text = await r.text();
      if (!r.ok) return json({ error: `order_list_load refused: ${text.slice(0, 300)}` }, 502);
      return json(text ? JSON.parse(text) : { ok: true });
    } finally { clearTimeout(t); }
  } catch (e) {
    return json({ error: String((e as Error)?.message ?? e) }, 500);
  }
});
