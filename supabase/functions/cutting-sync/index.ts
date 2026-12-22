// Supabase Edge Function: cutting-sync   (Tools 3.26, 18 Dec 2026)
//
// The door the always on server program (gidc-cutting-sync.ps1) uses for
// the shop's Cutting screen. Built like production-board-sync: one secret,
// plain HTTP, no imports. Needs sql/cutting.sql run first.
//
// Deploy: named exactly cutting-sync, Verify JWT OFF (the server sends its
// own key). Secret: KPI_IMPORT_KEY, the same one the other syncs use.
//
// POST with header x-gidc-key and a JSON body, one of:
//   { "action": "heartbeat" }
//   { "action": "load", "from": "2026-12-04", "to": "2027-01-08", "orders": [ ... ] }
//       every order with a Schedule Cut Date in the window, with its door
//       lines and panels; replaces the window all or nothing.
//   { "action": "files" }          what drawings are up there already (path, sha)
//   { "action": "file", "order_id": 5048, "name": "1.pdf", "sha": "...", "data": "<base64>" }
//       one door drawing PDF from the job folder, into Storage cut-drawings
//   { "action": "pending" }        scans the server has to write into Access
//   { "action": "report", "results": [ { "id": 1, "state": "written", "note": "...", "old_status": 1 } ] }
//   { "action": "status_pending" } what Finishing and Packing say each touched door line should be
//   { "action": "status_report", "results": [ { "line": 1, "state": "written", "status_id": 7, ... } ] }
//   { "action": "paint_pending" }  20 Dec: door paint colours signed for (sql/paint-signoff.sql)
//   { "action": "paint_report", "results": [ { "id": 1, "state": "done", "note": "...", "lines": [...] } ] }
//
// It never touches Access. The server takes the pending scans, saves them on
// its own disk, and writes Access locally (Andrew, 16 Dec 2026).

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-gidc-key",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const DAY = /^\d{4}-\d{2}-\d{2}$/;
const NAME = /^[0-9]{1,4}[A-Za-z]?\.pdf$/;
const MAX_ORDERS = 2000;
const MAX_PDF = 15 * 1024 * 1024;

function sameSecret(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}
async function call(what: string, url: string, init: RequestInit, ms = 25000) {
  const stop = new AbortController();
  const t = setTimeout(() => stop.abort(), ms);
  try {
    const r = await fetch(url, { ...init, signal: stop.signal });
    console.log(`${what}: ${r.status}`);
    return r;
  } finally { clearTimeout(t); }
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
      const r = await call(fn, `${url}/rest/v1/rpc/${fn}`, { method: "POST", headers: admin, body: JSON.stringify(args) });
      const text = await r.text();
      if (!r.ok) throw new Error(`${fn} refused: ${text.slice(0, 300)}`);
      return text ? JSON.parse(text) : null;
    };
    const action = String(b.action ?? "");

    if (action === "heartbeat") return json(await rpc("cut_load", { p_orders: null, p_from: null, p_to: null }));

    if (action === "load") {
      const from = String(b.from ?? ""), to = String(b.to ?? "");
      if (!DAY.test(from) || !DAY.test(to) || to < from) return json({ error: "from and to must be dates" }, 400);
      if (!Array.isArray(b.orders)) return json({ error: "orders must be a list" }, 400);
      const orders = b.orders as Record<string, unknown>[];
      if (orders.length > MAX_ORDERS) return json({ error: `At most ${MAX_ORDERS} orders` }, 413);
      const dropped: string[] = [];
      const good = orders.filter((o) => {
        const id = Number(o.order_id), day = String(o.cut_date ?? "").slice(0, 10);
        if (!Number.isInteger(id) || id <= 0) { dropped.push(`order ${o.order_id}`); return false; }
        if (!DAY.test(day)) { dropped.push(`order ${id}: cut date ${o.cut_date}`); return false; }
        if (!Array.isArray(o.lines)) { dropped.push(`order ${id}: no lines`); return false; }
        o.cut_date = day;
        return true;
      });
      const r = await rpc("cut_load", { p_orders: good, p_from: from, p_to: to });
      return json({ ...r, dropped: dropped.length ? dropped : undefined });
    }

    if (action === "files") {
      const r = await call("files", `${url}/rest/v1/cut_files?select=path,sha`, { headers: admin });
      if (!r.ok) return json({ error: "Could not list files", detail: await r.text() }, 500);
      return json({ files: await r.json() });
    }

    if (action === "file") {
      const id = Number(b.order_id), name = String(b.name ?? ""), sha = String(b.sha ?? "");
      if (!Number.isInteger(id) || id <= 0) return json({ error: "order_id" }, 400);
      if (!NAME.test(name)) return json({ error: "name must look like 12.pdf or 12A.pdf" }, 400);
      if (!/^[0-9a-f]{40,64}$/i.test(sha)) return json({ error: "sha" }, 400);
      let bytes: Uint8Array;
      try { bytes = Uint8Array.from(atob(String(b.data ?? "")), (c) => c.charCodeAt(0)); }
      catch { return json({ error: "data must be base64" }, 400); }
      if (!bytes.length || bytes.length > MAX_PDF) return json({ error: "PDF empty or too big" }, 413);
      if (String.fromCharCode(...bytes.slice(0, 4)) !== "%PDF") return json({ error: "Not a PDF" }, 400);
      const path = `${id}/${name}`;
      const up = await call("upload", `${url}/storage/v1/object/cut-drawings/${path}`, {
        method: "POST",
        headers: { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "application/pdf", "x-upsert": "true" },
        body: bytes,
      }, 60000);
      if (!up.ok) return json({ error: "Upload refused", detail: await up.text() }, 500);
      await rpc("cut_file_saved", { p_path: path, p_order: id, p_opening: name.replace(/\.pdf$/i, ""), p_sha: sha.toLowerCase(), p_bytes: bytes.length });
      return json({ saved: path });
    }

    if (action === "pending") return json({ scans: await rpc("cut_pending", {}) });

    // 19 Dec: Finishing and Packing door statuses (sql/door-status.sql)
    if (action === "status_pending") return json({ lines: await rpc("door_status_targets", {}) });
    if (action === "status_report") {
      if (!Array.isArray(b.results)) return json({ error: "results must be a list" }, 400);
      return json(await rpc("door_status_report", { p_results: b.results }));
    }

    // 20 Dec: the paint sign off, on site or by email (sql/paint-signoff.sql)
    if (action === "paint_pending") return json({ writes: await rpc("paint_access_pending", {}) });
    if (action === "paint_report") {
      if (!Array.isArray(b.results)) return json({ error: "results must be a list" }, 400);
      return json(await rpc("paint_access_report", { p_results: b.results }));
    }

    if (action === "report") {
      if (!Array.isArray(b.results)) return json({ error: "results must be a list" }, 400);
      return json(await rpc("cut_report", { p_results: b.results }));
    }

    return json({ error: "Unknown action" }, 400);
  } catch (e) {
    console.log("failed:", (e as Error)?.message ?? e);
    return json({ error: (e as Error)?.message ?? "Something went wrong" }, 500);
  }
});
