// Supabase Edge Function: access-write-sync   (dealer portal 2.33, 19 Dec 2026)
//
// The door the always on server program (gidc-access-write.ps1 on SVR-GDDC)
// uses for Write To Access. Built like cutting-sync: one secret, plain HTTP,
// no imports. Needs sql/access-write.sql run first.
//
// Deploy: named exactly access-write-sync. The server sends its own key
// (x-gidc-key, the KPI_IMPORT_KEY secret the other syncs use).
//
// POST with header x-gidc-key and a JSON body, one of:
//   { "action": "take", "target": "test" | "live" | "nowrite" }
//                              the oldest queued plan, now marked taken
//                              ({ "job": null } when there is none)
//   { "action": "done", "id": 7, "status": "written" | "refused" | "failed",
//     "message": "...", "result": { "estimate_id": .., "order_id": .., "order_no": .., ... } }
//   { "action": "dealers", "rows": [ { "dealer_code": "SFD", "street": "...", ... } ] }
//
// It never touches Access. The server saves the plan on its own disk and
// writes Access locally (Andrew, 16 Dec 2026).

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-gidc-key",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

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
    const given = req.headers.get("x-gidc-key") ?? "";
    if (!given || !sameSecret(given, secret)) return json({ error: "Not allowed" }, 401);

    let b: Record<string, unknown>;
    try { b = await req.json(); } catch { return json({ error: "Bad request" }, 400); }
    const admin = { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "application/json" };
    const rpc = async (fn: string, args: unknown) => {
      const r = await fetch(`${url}/rest/v1/rpc/${fn}`, { method: "POST", headers: admin, body: JSON.stringify(args) });
      const text = await r.text();
      console.log(`${fn}: ${r.status}`);
      if (!r.ok) throw new Error(`${fn} refused: ${text.slice(0, 300)}`);
      return text ? JSON.parse(text) : null;
    };
    const action = String(b.action ?? "");

    if (action === "take") {
      // what the server writes to (Andrew 19 Dec: TEST orders must not be forgotten)
      const target = String(b.target ?? "");
      if (["test", "live", "nowrite"].indexOf(target) !== -1) {
        try { await rpc("gidc_access_write_seen", { p_target: target }); } catch (_) { /* older SQL */ }
      }
      const rows = await rpc("gidc_access_write_take", {});
      return json({ job: Array.isArray(rows) && rows.length ? rows[0] : null });
    }
    if (action === "done") {
      const id = Number(b.id), status = String(b.status ?? "");
      if (!Number.isInteger(id) || id <= 0) return json({ error: "id" }, 400);
      if (["written", "refused", "failed"].indexOf(status) === -1) return json({ error: "status" }, 400);
      await rpc("gidc_access_write_done", {
        p_job: id, p_status: status, p_message: String(b.message ?? "").slice(0, 2000),
        p_result: b.result && typeof b.result === "object" ? b.result : null,
      });
      return json({ ok: true });
    }
    if (action === "dealers") {
      if (!Array.isArray(b.rows)) return json({ error: "rows must be a list" }, 400);
      if (b.rows.length > 500) return json({ error: "At most 500 dealers" }, 413);
      return json({ saved: await rpc("gidc_access_dealer_details", { p_rows: b.rows }) });
    }
    return json({ error: "Unknown action" }, 400);
  } catch (e) {
    console.log("failed:", (e as Error)?.message ?? e);
    return json({ error: (e as Error)?.message ?? "Something went wrong" }, 500);
  }
});
