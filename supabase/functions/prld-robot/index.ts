// Supabase Edge Function: prld-robot
//
// Andrew, 16 Dec 2026. The go between for the PRLD robot on the server
// (SVR-GDDC) and for Final Measure's "Send PRLD File" button. See
// sql/prld-robot.sql for the whole story and powershell/prld-to-xml/ for
// the server side.
//
// Deploy: named exactly prld-robot, Verify JWT ON is fine (both callers
// send the publishable key as a Bearer at least).
// Secrets: KPI_IMPORT_KEY (the server's key, the same one every server
// job already uses). SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, and
// SUPABASE_ANON_KEY are Supabase's own.
//
// TWO KINDS OF CALLER
//
//  1. Final Measure, signed in (Authorization: Bearer <user token>):
//       {action:"upload_prld", order_id, name, data:<base64>}
//     Only someone who may use Final Measure, only on an order Final
//     Measure may open. The PRLD goes in the order-files bucket beside
//     the order's other files, kind "prld", replacing the one before it
//     (one of each kind, newest wins, the portal's own rule).
//
//  2. The server (x-gidc-key: KPI_IMPORT_KEY):
//       {action:"queue", from:"2026-12-16"}  what needs doing
//       {action:"report", order_id, stage, prld_path, ok, message, folder,
//        project, pdfs, xml_name, xml:<base64>}
//     Stage 1 with ok and an XML: the XML goes on the order as its
//     Proliner file (kind "proliner"), replacing the one before it.
//     Every report is a row in prld_robot_runs.

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-gidc-key",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const BUCKET = "order-files";
const MAX_FILE = 20 * 1024 * 1024;
const MAX_TRIES = 3;                 // failures on one PRLD before the robot stops trying it
const STAGE2_STATUSES = ["doors_ordered"];
const OPEN_STATUSES = ["draft", "under_review", "doors_ordered", "in_production", "on_hold"];

function sameSecret(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}
const safeName = (n: string) => String(n || "").replace(/[^\w.\- ]+/g, "_").slice(0, 120);
const b64ToBytes = (s: string) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));

type FileEntry = { name: string; path: string; size?: number; kind?: string; at?: string; by?: string };
type Order = {
  id: string; dealer_id: string; status: string; order_ref?: string; customer_name?: string;
  customer_addr?: string; customer_city?: string; access_order_id?: number | null;
  access_order_no?: string | null; files?: FileEntry[] | null; form?: { fromJob?: unknown } | null;
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const url = Deno.env.get("SUPABASE_URL") ?? "";
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const secret = Deno.env.get("KPI_IMPORT_KEY") ?? "";
  if (!url || !service) return json({ error: "This function cannot see its own environment." }, 500);

  const svc = (extra: Record<string, string> = {}) =>
    ({ apikey: service, Authorization: `Bearer ${service}`, ...extra });
  const rest = (path: string, init: RequestInit = {}) =>
    fetch(`${url}/rest/v1/${path}`, { ...init, headers: { ...svc({ "Content-Type": "application/json" }), ...(init.headers ?? {}) } });
  const store = (path: string, init: RequestInit = {}) =>
    fetch(`${url}/storage/v1/object/${BUCKET}/${encodeURI(path)}`, { ...init, headers: { ...svc(), ...(init.headers ?? {}) } });

  async function getOrder(id: string): Promise<Order | null> {
    const r = await rest(`dealer_orders?id=eq.${encodeURIComponent(id)}&select=id,dealer_id,status,order_ref,files,form`);
    if (!r.ok) throw new Error(`Could not read the order (${r.status})`);
    const rows = await r.json();
    return rows[0] ?? null;
  }
  /* put a file on the order as the newest of its kind; older ones of that
     kind leave the order and the bucket, as the portal itself does */
  async function attach(o: Order, name: string, bytes: Uint8Array, type: string, kind: string, by: string) {
    const path = `${o.dealer_id}/${crypto.randomUUID()}/${safeName(name)}`;
    const up = await store(path, { method: "POST", headers: { "Content-Type": type }, body: bytes });
    if (!up.ok) throw new Error(`Could not keep ${name}: ${up.status} ${await up.text()}`);
    const files = (o.files ?? []);
    const old = files.filter((f) => f.kind === kind);
    const entry: FileEntry = { name, path, size: bytes.length, kind, at: new Date().toISOString(), by };
    const next = files.filter((f) => f.kind !== kind).concat([entry]);
    const p = await rest(`dealer_orders?id=eq.${o.id}`, { method: "PATCH", headers: { Prefer: "return=minimal" },
      body: JSON.stringify({ files: next }) });
    if (!p.ok) {
      await store(path, { method: "DELETE" });
      throw new Error(`Could not put ${name} on the order: ${p.status} ${await p.text()}`);
    }
    for (const f of old) { try { await store(f.path, { method: "DELETE" }); } catch { /* gone already */ } }
    return entry;
  }

  /* One email when the robot gives up on a PRLD (MAX_TRIES failures), so
     nothing sits waiting without anybody knowing. Same Resend account and
     sender as the order emails. */
  async function alert(row: Record<string, unknown>, ref: string): Promise<boolean> {
    const key = Deno.env.get("RESEND_API_KEY") ?? "";
    const from = Deno.env.get("ORDER_EMAIL_FROM") ?? "";
    const to = Deno.env.get("PRLD_ROBOT_ALERT_TO") ?? "andrew@grinyer.ca";
    if (!key || !from) return false;
    const stage = row.stage === 1 ? "make the XML from the Final Measure PRLD" : "make the door PDFs and final XML (Doors Ordered)";
    const text = [
      `The PRLD robot on the server could not ${stage} for ${ref || "an order"}, after ${MAX_TRIES} tries, and has stopped trying this file.`,
      "", `Why: ${row.message ?? "no reason given"}`,
      row.folder ? `Order folder: ${row.folder}` : "",
      row.project ? `Factory Door Pro project: ${row.project}` : "",
      "", "Sending the PRLD again (Final Measure or the portal) makes it try again.",
      "Ask Claude in the GIDC project to look; it can read the robot's log on the server.",
    ].filter((x) => x !== null).join("\n");
    try {
      const r = await fetch("https://api.resend.com/emails", { method: "POST",
        headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
        body: JSON.stringify({ from, to: [to], subject: `PRLD robot stopped: ${ref || "an order"}`, text }) });
      return r.ok;
    } catch { return false; }
  }

  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Bad request" }, 400); }
  const action = String(body.action ?? "");

  try {
    // ---------------- Final Measure: send the PRLD ----------------
    if (action === "upload_prld") {
      const token = (req.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "");
      const orderId = String(body.order_id ?? "");
      const name = safeName(String(body.name ?? ""));
      if (!token || !orderId) return json({ error: "Sign in again" }, 401);
      if (!/\.prld$/i.test(name)) return json({ error: "That is not a .prld file" }, 400);
      // asked as the person, so the database decides who may
      const can = await fetch(`${url}/rest/v1/rpc/can_see_prld_robot`, {
        method: "POST", headers: { apikey: anon || service, Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
        body: JSON.stringify({ p_order: orderId }) });
      if (!can.ok || (await can.json()) !== true) return json({ error: "Not allowed on this order" }, 403);
      const bytes = b64ToBytes(String(body.data ?? ""));
      if (!bytes.length || bytes.length > MAX_FILE) return json({ error: "That file is empty or too big" }, 400);
      const o = await getOrder(orderId);
      if (!o) return json({ error: "That order is no longer in the portal" }, 404);
      if (o.status === "shipped") return json({ error: "That order has shipped" }, 409);
      const who = await fetch(`${url}/auth/v1/user`, { headers: { apikey: anon || service, Authorization: `Bearer ${token}` } });
      const me = who.ok ? await who.json() : null;
      const entry = await attach(o, name, bytes, "application/octet-stream", "prld",
        "Final Measure" + (me?.email ? ` (${me.email})` : ""));
      return json({ ok: true, file: entry });
    }

    // ---------------- the server ----------------
    const given = req.headers.get("x-gidc-key") ?? "";
    if (!secret || !given || !sameSecret(given, secret)) return json({ error: "Not allowed" }, 401);

    if (action === "queue") {
      const from = String(body.from ?? "");
      if (!/^\d{4}-\d{2}-\d{2}/.test(from)) return json({ error: "Send from: the first day to work on" }, 400);
      const r = await rest(`dealer_orders?status=in.(${OPEN_STATUSES.join(",")})` +
        `&files=cs.${encodeURIComponent('[{"kind":"prld"}]')}` +
        `&select=id,dealer_id,status,order_ref,customer_name,customer_addr,customer_city,access_order_id,access_order_no,files,form->fromJob`);
      if (!r.ok) return json({ error: `Could not read orders: ${r.status} ${await r.text()}` }, 500);
      const orders: (Order & { fromJob?: unknown })[] = await r.json();
      const ids = orders.map((o) => o.id);
      let runs: { order_id: string; stage: number; prld_path: string; ok: boolean }[] = [];
      if (ids.length) {
        const rr = await rest(`prld_robot_runs?order_id=in.(${ids.join(",")})&select=order_id,stage,prld_path,ok`);
        if (!rr.ok) return json({ error: `Run sql/prld-robot.sql first (${rr.status})` }, 500);
        runs = await rr.json();
      }
      const jobs = [];
      for (const o of orders) {
        const prld = (o.files ?? []).filter((f) => f.kind === "prld")
          .sort((a, b) => String(a.at ?? "").localeCompare(String(b.at ?? ""))).pop();
        if (!prld || String(prld.at ?? "") < from) continue;
        const stages: number[] = [];
        if (o.fromJob) stages.push(1);
        if (STAGE2_STATUSES.includes(o.status)) stages.push(2);
        for (const stage of stages) {
          const mine = runs.filter((x) => x.order_id === o.id && x.stage === stage && x.prld_path === prld.path);
          if (mine.some((x) => x.ok)) continue;
          if (mine.length >= MAX_TRIES) continue;
          const s = await fetch(`${url}/storage/v1/object/sign/${BUCKET}/${encodeURI(prld.path)}`,
            { method: "POST", headers: svc({ "Content-Type": "application/json" }), body: JSON.stringify({ expiresIn: 3600 }) });
          if (!s.ok) continue;
          const signed = (await s.json()).signedURL;
          jobs.push({
            order_id: o.id, stage, status: o.status, order_ref: o.order_ref, grinyer: !!o.fromJob,
            customer_name: o.customer_name, customer_addr: o.customer_addr, customer_city: o.customer_city,
            access_order_id: o.access_order_id ?? null, access_order_no: o.access_order_no ?? null,
            prld_name: prld.name, prld_path: prld.path, prld_at: prld.at, tries: mine.length,
            prld_url: `${url}/storage/v1${signed}`,
          });
        }
      }
      return json({ ok: true, jobs });
    }

    if (action === "report") {
      const orderId = String(body.order_id ?? "");
      const stage = Number(body.stage);
      if (!orderId || ![1, 2].includes(stage)) return json({ error: "order_id and stage 1 or 2" }, 400);
      const ok = body.ok === true;
      let xmlPath: string | null = null;
      if (ok && stage === 1 && body.xml) {
        const o = await getOrder(orderId);
        if (!o) return json({ error: "That order is no longer in the portal" }, 404);
        const bytes = b64ToBytes(String(body.xml));
        const entry = await attach(o, safeName(String(body.xml_name ?? "measurements.xml")), bytes, "text/xml",
          "proliner", "PRLD robot (Factory Door Pro)");
        xmlPath = entry.path;
      }
      const row = {
        order_id: orderId, stage, prld_path: String(body.prld_path ?? "") || null, ok,
        message: String(body.message ?? "").slice(0, 2000) || null,
        folder: String(body.folder ?? "") || null, project: String(body.project ?? "") || null,
        xml_path: xmlPath, pdfs: body.pdfs == null ? null : Number(body.pdfs),
      };
      const ins = await rest("prld_robot_runs", { method: "POST", headers: { Prefer: "return=minimal" }, body: JSON.stringify(row) });
      if (!ins.ok) return json({ error: `Could not note the run: ${ins.status} ${await ins.text()}` }, 500);
      // the last try on this PRLD failed: the robot stops trying it, so tell Andrew
      let emailed = false;
      if (!ok && Number(body.tries ?? 0) + 1 >= MAX_TRIES) emailed = await alert(row, String(body.order_ref ?? ""));
      return json({ ok: true, xml_path: xmlPath, emailed });
    }

    return json({ error: "Unknown action" }, 400);
  } catch (e) {
    console.log("prld-robot failed:", (e as Error)?.message ?? e);
    return json({ error: (e as Error)?.message ?? String(e) }, 500);
  }
});
