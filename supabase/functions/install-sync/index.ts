// Supabase Edge Function: install-sync
//
// Installer App, Tools 3.113 (Andrew 23 Dec 2026). The door the always on
// server program (gidc-installer-sync.ps1) pushes the truck appointments
// through, with each customer's address, phone and email, for the
// installer app. Built like production-board-sync: one secret, plain
// HTTP, no imports.
//
// Deploy:  named exactly install-sync, Verify JWT OFF (the server sends its
//          own key). Needs sql/installer.sql run first.
// Secrets: KPI_IMPORT_KEY, the same one every server sync uses.
//
// ACCEPTS  POST with x-gidc-key, and either { "heartbeat": true }
//          or { "from": "2026-12-22", "to": "2027-01-05", "jobs": [ ... ] }
//          which replaces every appointment from "from" to "to".
//          { "action": "files" }  the closet PDFs up here already (path, sha),
//                                 plus closet_orders: open retail orders with closets
//          { "action": "checked", "orders": [...] }  folder walk result (see below)
//          { "action": "file", "order_id": 5210, "name": "Closet Design.pdf",
//            "sha": "...", "data": "<base64>" }  one closet PDF from the
//            customer's order folder (Andrew 23 Dec: "Customer order folder")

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
const MAX_JOBS = 3000;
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
const TRUCKS = new Set(["GMC 1", "GMC 2", "Ford", "Muffin"]);
const txt = (v: unknown, n: number) => v == null ? null : String(v).trim().slice(0, n);
// A closet DRAWING by its file name (Andrew 24 Dec: drawings only, never pricing or
// forms). It must say closet and design, drawing, layout or elevation, and must not
// look like a form, signed contract, quote, price list, order or invoice.
const closetDrawing = (name: string) => /closet/i.test(name) && /(design|drawing|layout|elevation|render)/i.test(name)
  && !/((?<![a-z])(sign|form|order|terms)|contract|agreement|quot|pric|invoice|estimate|receipt|deposit|payment)/i.test(name);
const num = (v: unknown) => { const x = Number(v); return Number.isFinite(x) ? x : NaN; };
const EMAIL = /^[^\s@,;<>]+@[^\s@,;<>]+\.[^\s@,;<>]+$/;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL") ?? "";
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const secret = Deno.env.get("KPI_IMPORT_KEY") ?? "";
    if (!url || !service) return json({ error: "This function cannot see its own environment." }, 500);
    if (!secret) return json({ error: "No import key is set up yet. Add KPI_IMPORT_KEY." }, 400);
    const given = req.headers.get("x-gidc-key") ?? "";
    if (!given || !sameSecret(given, secret)) {
      console.log("refused: wrong or missing x-gidc-key");
      return json({ error: "Not allowed" }, 401);
    }
    let b: Record<string, unknown>;
    try { b = await req.json(); } catch { return json({ error: "Bad request" }, 400); }
    const asAdmin = { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "application/json" };
    const rpc = (args: unknown) => call("load", `${url}/rest/v1/rpc/install_jobs_load`,
      { method: "POST", headers: asAdmin, body: JSON.stringify(args) });

    if (b.action === "files") {
      // Andrew 24 Dec: "The installers and orders shouldn't have all the other pricing and
      // forms. Just the closet drawings." Copies whose name is not a closet drawing come out
      // of the bucket and the table here, on every walk (the originals on the server stay).
      const all = await call("files", `${url}/rest/v1/install_closet_files?select=path,name,sha`, { headers: asAdmin });
      if (!all.ok) return json({ error: "Could not list files", detail: await all.text() }, 500);
      const bad = ((await all.json()) as { path: string; name: string }[]).filter((f) => !closetDrawing(f.name)).map((f) => f.path);
      if (bad.length) {
        const del = await call("unstore", `${url}/storage/v1/object/install-closets`, {
          method: "DELETE", headers: asAdmin, body: JSON.stringify({ prefixes: bad.map((p) => decodeURIComponent(p)) }) });
        if (del.ok) {
          const q = bad.map((p) => `"${p.replace(/"/g, '\\"')}"`).join(",");
          await call("unrecord", `${url}/rest/v1/install_closet_files?path=in.(${encodeURIComponent(q)})`, { method: "DELETE", headers: asAdmin });
          console.log(`removed ${bad.length} closet copies that are not drawings`);
        }
      }
      const r = await call("files", `${url}/rest/v1/install_closet_files?select=path,sha`, { headers: asAdmin });
      if (!r.ok) return json({ error: "Could not list files", detail: await r.text() }, 500);
      // Order Details thread 24 Dec: every open retail order with closets
      // (order_list), so its closet drawings go up too, not only installer jobs.
      // Who may open them is unchanged: install_order_ok / can_see_order_detail.
      const o = await call("closet orders", `${url}/rest/v1/order_list?select=order_id,client,sold,status&dealer=is.false&kinds=cs.%7Bclosets%7D`, { headers: asAdmin });
      const orders = o.ok ? ((await o.json()) as { status?: string }[]).filter((x) => !/complet|cancel|invoic/i.test(String(x.status ?? ""))) : [];
      return json({ files: await r.json(), closet_orders: orders });
    }
    if (b.action === "file") {
      const id = num(b.order_id), name = String(b.name ?? "").trim(), sha = String(b.sha ?? "").toLowerCase();
      if (!Number.isInteger(id) || id <= 0) return json({ error: "order_id" }, 400);
      if (!/^[^\/\\:*?"<>|]{1,120}\.pdf$/i.test(name)) return json({ error: "name must be a PDF file name" }, 400);
      if (!closetDrawing(name)) return json({ skipped: "not a closet drawing", name });
      if (!/^[0-9a-f]{64}$/.test(sha)) return json({ error: "sha" }, 400);
      let bytes: Uint8Array;
      try { bytes = Uint8Array.from(atob(String(b.data ?? "")), (c) => c.charCodeAt(0)); } catch { return json({ error: "data must be base64" }, 400); }
      if (!bytes.length || bytes.length > 20 * 1024 * 1024) return json({ error: "PDF empty or over 20 MB" }, 413);
      const path = `${id}/${sha.slice(0, 12)}-${encodeURIComponent(name.replace(/\s+/g, " "))}`;
      const up = await call("upload", `${url}/storage/v1/object/install-closets/${path}`, {
        method: "POST", headers: { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "application/pdf", "x-upsert": "true" }, body: new Blob([bytes as BlobPart]) });
      if (!up.ok) return json({ error: "Upload failed", detail: await up.text() }, 500);
      const row = await call("record", `${url}/rest/v1/install_closet_files?on_conflict=path`, {
        method: "POST", headers: { ...asAdmin, Prefer: "resolution=merge-duplicates" },
        body: JSON.stringify({ path, order_id: id, name, sha, bytes: bytes.length, saved_at: new Date().toISOString() }) });
      if (!row.ok) return json({ error: "Could not record the file", detail: await row.text() }, 500);
      // an older copy of the same file name for this order goes
      await call("tidy", `${url}/rest/v1/install_closet_files?order_id=eq.${id}&name=eq.${encodeURIComponent(name)}&path=neq.${encodeURIComponent(path)}`,
        { method: "DELETE", headers: asAdmin });
      return json({ saved: path });
    }
    // After each closet walk (24 Dec): { "action": "checked", "orders": [{ "order_id": 5210,
    // "found": true, "shas": ["..."] }] }. Every order gets its checked time. Only
    // an order whose folder WAS found loses the files no longer in it (renamed or
    // deleted on the server), so a missed folder or network hiccup never wipes a copy.
    if (b.action === "checked") {
      const list = Array.isArray(b.orders) ? b.orders as Record<string, unknown>[] : [];
      if (!list.length) return json({ checked: 0, removed: 0 });
      const now = new Date().toISOString();
      const rows = list.map((o) => ({ order_id: num(o.order_id), checked_at: now, folder_found: o.found === true }))
        .filter((o) => Number.isInteger(o.order_id) && (o.order_id as number) > 0);
      const up = await call("checks", `${url}/rest/v1/install_closet_checks?on_conflict=order_id`, {
        method: "POST", headers: { ...asAdmin, Prefer: "resolution=merge-duplicates" }, body: JSON.stringify(rows) });
      if (!up.ok) return json({ error: "Could not record the checks", detail: await up.text() }, 500);
      const found = new Map<number, Set<string>>();
      for (const o of list) {
        const id = num(o.order_id);
        if (o.found !== true || !Number.isInteger(id) || id <= 0) continue;
        found.set(id, new Set((Array.isArray(o.shas) ? o.shas : []).map((x) => String(x).toLowerCase())));
      }
      let removed = 0;
      if (found.size) {
        const r = await call("have", `${url}/rest/v1/install_closet_files?select=path,order_id,sha&order_id=in.(${[...found.keys()].join(",")})`, { headers: asAdmin });
        if (!r.ok) return json({ error: "Could not list files", detail: await r.text() }, 500);
        const gone = ((await r.json()) as { path: string; order_id: number; sha: string }[])
          .filter((f) => !found.get(f.order_id)?.has(String(f.sha).toLowerCase())).map((f) => f.path);
        if (gone.length) {
          const del = await call("unstore", `${url}/storage/v1/object/install-closets`, {
            method: "DELETE", headers: asAdmin, body: JSON.stringify({ prefixes: gone.map((p) => decodeURIComponent(p)) }) });   // the row keeps the name URL encoded
          if (!del.ok) return json({ error: "Could not remove old files", detail: await del.text() }, 500);
          const q = gone.map((p) => `"${p.replace(/"/g, '\\"')}"`).join(",");
          const d2 = await call("unrecord", `${url}/rest/v1/install_closet_files?path=in.(${encodeURIComponent(q)})`, { method: "DELETE", headers: asAdmin });
          if (!d2.ok) return json({ error: "Could not remove old rows", detail: await d2.text() }, 500);
          removed = gone.length;
        }
      }
      return json({ checked: rows.length, removed });
    }
    if (b.heartbeat === true) {
      const r = await rpc({ p_jobs: null, p_from: null, p_to: null });
      if (!r.ok) return json({ error: "Heartbeat refused", detail: await r.text() }, 500);
      return json({ heartbeat: true });
    }
    const from = String(b.from ?? ""), to = String(b.to ?? "");
    if (!DAY.test(from) || !DAY.test(to) || to < from) return json({ error: "from and to must be dates" }, 400);
    const jobs = Array.isArray(b.jobs) ? b.jobs as Record<string, unknown>[] : null;
    if (!jobs) return json({ error: "jobs must be a list" }, 400);
    if (jobs.length > MAX_JOBS) return json({ error: `Too many in one go. Send at most ${MAX_JOBS}.` }, 413);

    const dropped: string[] = [];
    const good: Record<string, unknown>[] = [];
    for (const a of jobs) {
      const id = num(a.appt_id), at = String(a.starts_at ?? "").slice(0, 19);
      if (!Number.isInteger(id) || id <= 0) { dropped.push(`appointment ${a.appt_id}`); continue; }
      if (!STAMP.test(at) || at.slice(0, 10) < from || at.slice(0, 10) > to) { dropped.push(`appointment ${id}: time`); continue; }
      const truck = txt(a.truck, 40) ?? "";
      if (!TRUCKS.has(truck)) { dropped.push(`appointment ${id}: truck ${truck}`); continue; }
      const mins = num(a.minutes), oid = num(a.order_id), doors = num(a.doors);
      const email = txt(a.email, 160) ?? "";
      good.push({
        appt_id: id, truck, kind: txt(a.kind, 20), starts_at: at,
        minutes: Number.isInteger(mins) && mins >= 0 && mins < 10000 ? mins : null,
        order_id: Number.isInteger(oid) && oid > 0 ? oid : null, order_no: txt(a.order_no, 40),
        client: txt(a.client, 160), first_name: txt(a.first_name, 80), last_name: txt(a.last_name, 80),
        address: txt(a.address, 240), city: txt(a.city, 80), postal: txt(a.postal, 12),
        phone: txt(a.phone, 40), email: EMAIL.test(email) ? email : null,
        notes: txt(a.notes, 600), team: txt(a.team, 200),
        doors: doors >= 0 && doors < 10000 ? doors : null, order_status: txt(a.order_status, 60),
      });
    }
    const ran = await rpc({ p_jobs: good, p_from: from, p_to: to });
    if (!ran.ok) return json({ error: "The appointments would not load", detail: await ran.text() }, 500);
    return json({ sent: jobs.length, ...(await ran.json()), dropped: dropped.length ? dropped : undefined });
  } catch (e) {
    console.log("failed:", (e as Error)?.message ?? e);
    return json({ error: (e as Error)?.message ?? "Something went wrong" }, 500);
  }
});
