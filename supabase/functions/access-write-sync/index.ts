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
//   { "action": "done", "id": 7, "status": "written" | "previewed" | "refused" | "failed",
//     "message": "...", "result": { "estimate_id": .., "order_id": .., "order_no": .., ... } }
//   { "action": "dealers", "rows": [ { "dealer_code": "SFD", "street": "...", ... } ] }
//   { "action": "orderform", "id": 7 }
//                              a link (10 minutes) to that job's order form,
//                              for the customer's order folder (portal 2.41,
//                              Andrew 20 Dec): the one kept when the order
//                              was accepted, else the one kept when the
//                              dealer submitted it. { "form": null } if none.
//                              Only a file that job's own order names.
//                              Also "files": the dealer's own Proliner
//                              .xml and .prld on the order (newest of each),
//                              each { name, kind, url }, for the same folder.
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
      if (["written", "previewed", "refused", "failed"].indexOf(status) === -1) return json({ error: "status" }, 400);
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
    if (action === "orderform") {
      const id = Number(b.id);
      if (!Number.isInteger(id) || id <= 0) return json({ error: "id" }, 400);
      const get = async (path: string) => {
        const r = await fetch(`${url}/rest/v1/${path}`, { headers: admin });
        if (!r.ok) throw new Error(`read ${path.split("?")[0]} refused: ${(await r.text()).slice(0, 300)}`);
        return await r.json();
      };
      const jobs = await get(`access_write_jobs?id=eq.${id}&select=order_id,plan`);
      if (!Array.isArray(jobs) || !jobs.length) return json({ error: "No such job" }, 404);
      const plan = (jobs[0].plan ?? {}) as Record<string, unknown>;
      let form = plan.orderForm as { path?: string; name?: string } | undefined;
      let from = "accepted";
      if (!form || !form.path) {
        const orders = await get(`dealer_orders?id=eq.${jobs[0].order_id}&select=files`);
        const files = (Array.isArray(orders) && orders.length && Array.isArray(orders[0].files)) ? orders[0].files : [];
        const kept = files.filter((f: Record<string, unknown>) => f && f.kind === "orderform" && f.path);
        form = kept.length ? kept[kept.length - 1] : undefined;
        from = "submitted";
      }
      const sign = async (path: string) => {
        const s = await fetch(`${url}/storage/v1/object/sign/order-files/${encodeURI(path)}`,
          { method: "POST", headers: admin, body: JSON.stringify({ expiresIn: 600 }) });
        return s.ok ? `${url}/storage/v1${(await s.json()).signedURL}` : null;
      };
      // the dealer's own Proliner files (Andrew 20 Dec): newest .xml and newest .prld
      const ord = await get(`dealer_orders?id=eq.${jobs[0].order_id}&select=files`);
      const all = (Array.isArray(ord) && ord.length && Array.isArray(ord[0].files)) ? ord[0].files : [];
      const kindOf = (f: Record<string, unknown>) => String(f.kind ?? "") ||
        (/\.xml$/i.test(String(f.name ?? "")) ? "proliner" : /\.prld$/i.test(String(f.name ?? "")) ? "prld" : "");
      const files: { name: string; kind: string; url: string }[] = [];
      for (const k of ["proliner", "prld"]) {
        const hit = all.filter((f: Record<string, unknown>) => f && f.path && kindOf(f) === k);
        if (!hit.length) continue;
        const f = hit[hit.length - 1];
        const u = await sign(String(f.path));
        if (u) files.push({ name: String(f.name ?? (k === "prld" ? "Proliner.prld" : "Proliner.xml")), kind: k, url: u });
      }
      if (!form || !form.path) return json({ form: null, files });
      const signed = await sign(String(form.path));
      if (!signed) return json({ form: null, files, error: "The kept order form could not be found" });
      return json({ form: { name: String(form.name ?? "Order Form.xlsx"), from, url: signed }, files });
    }
    return json({ error: "Unknown action" }, 400);
  } catch (e) {
    console.log("failed:", (e as Error)?.message ?? e);
    return json({ error: (e as Error)?.message ?? "Something went wrong" }, 500);
  }
});
