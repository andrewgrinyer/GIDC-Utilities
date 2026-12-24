import { PDFDocument, StandardFonts, degrees, rgb } from "npm:pdf-lib@1.17.1";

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
//     Andrew 24 Dec 2026: stage 1 (the PRLD the tech sends from Final
//     Measure) makes DRAFT drawings only, no XML. The report carries
//     drafts:[{door, data:<base64 PDF>}]; each gets DRAFT across it here,
//     is kept in the bucket and listed on the run, and the stamped PDFs go
//     back to the robot for the order folder ("<name> GIDCRB DRAFT\N
//     DRAFT.pdf", a name the Cutting sync never reads). Final Measure
//     shows them ({action:"draft_links", order_id}, signed in).
//     Stage 2 is the final drawings and XML, made from the portal order:
//     dealer orders once they are in Access, Grinyer orders once the office
//     has accepted the order into the live Access (or Doors Ordered). On a
//     Grinyer order the final XML goes on the order as its Proliner file.
//     Every report is a row in prld_robot_runs.
//       {action:"request_done", request_id, ok, message, folder, pdfs}
//     A catch up asked for from the Cutting screen (prld_robot_requests,
//     Andrew 19 Dec): door PDFs and the final XML for an older order.
//     The queue answer carries these as "requests"; prld_url is empty when
//     the portal has no PRLD for that Access order (the robot then looks
//     for one in the order folder).
//   A failed report may carry picture:<base64 PNG>, the screen when it
//   failed; the email after the last try carries it.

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
// Andrew 21 Dec 2026: the door PDFs are made as soon as the order is in
// Access (Accept the Order, or linked to its Access job), not only once the
// portal says Doors Ordered.
const IN_ACCESS_STATUSES = ["under_review", "doors_ordered", "in_production", "on_hold"];
const OPEN_STATUSES = ["draft", "under_review", "doors_ordered", "in_production", "on_hold"];

function sameSecret(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}
const safeName = (n: string) => String(n || "").replace(/[^\w.\- ]+/g, "_").slice(0, 120);
const b64ToBytes = (s: string) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
function bytesToB64(b: Uint8Array): string {
  let s = "";
  for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode(...b.subarray(i, i + 0x8000));
  return btoa(s);
}
/* Andrew 24 Dec 2026: a shadow DRAFT across every page of a draft drawing,
   and a line at the foot saying what it is. */
async function stampDraft(bytes: Uint8Array, label: string): Promise<Uint8Array> {
  const doc = await PDFDocument.load(bytes, { ignoreEncryption: true });
  const bold = await doc.embedFont(StandardFonts.HelveticaBold);
  for (const page of doc.getPages()) {
    const { width, height } = page.getSize();
    const ang = Math.atan2(height, width);
    const size = Math.min(width, height) / 3.2;
    const tw = bold.widthOfTextAtSize("DRAFT", size);
    const cx = width / 2, cy = height / 2, up = size * 0.35;
    page.drawText("DRAFT", {
      x: cx - (tw / 2) * Math.cos(ang) + up * Math.sin(ang),
      y: cy - (tw / 2) * Math.sin(ang) - up * Math.cos(ang),
      size, font: bold, color: rgb(0.55, 0.55, 0.55), opacity: 0.28, rotate: degrees((ang * 180) / Math.PI),
    });
    page.drawText(label, { x: 16, y: 12, size: Math.max(7, Math.min(10, width / 70)), font: bold, color: rgb(0.75, 0.1, 0.1) });
  }
  return await doc.save();
}

type FileEntry = { name: string; path: string; size?: number; kind?: string; at?: string; by?: string };
type Order = {
  id: string; dealer_id: string; status: string; order_ref?: string; customer_name?: string;
  customer_addr?: string; customer_city?: string; access_order_id?: number | null;
  access_order_no?: string | null; files?: FileEntry[] | null; form?: { fromJob?: unknown } | null;
  fromJob?: unknown;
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
  async function alert(row: Record<string, unknown>, ref: string, picture = ""): Promise<boolean> {
    const key = Deno.env.get("RESEND_API_KEY") ?? "";
    const from = Deno.env.get("ORDER_EMAIL_FROM") ?? "";
    const to = Deno.env.get("PRLD_ROBOT_ALERT_TO") ?? "andrew@grinyer.ca";
    if (!key || !from) return false;
    const stage = row.stage === 1 ? "make the DRAFT drawings from the Final Measure PRLD"
      : row.stage === 3 ? "make the door PDFs and final XML asked for from the Cutting screen"
      : "make the final door PDFs and XML from the order";
    const text = [
      `The PRLD robot on the server could not ${stage} for ${ref || "an order"}, after ${MAX_TRIES} tries, and has stopped trying this file.`,
      "", `Why: ${row.message ?? "no reason given"}`,
      row.folder ? `Order folder: ${row.folder}` : "",
      row.project ? `Factory Door Pro project: ${row.project}` : "",
      picture ? "The picture attached is the Factory Door Pro screen when it stopped." : "",
      "", row.stage === 3 ? "Pressing the button on the Cutting screen again makes it try again."
        : "Sending the PRLD again (Final Measure or the portal) makes it try again.",
      "Ask Claude in the GIDC project to look; it can read the robot's log on the server.",
    ].filter((x) => x !== null).join("\n");
    try {
      const r = await fetch("https://api.resend.com/emails", { method: "POST",
        headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
        body: JSON.stringify({ from, to: [to], subject: `PRLD robot stopped: ${ref || "an order"}`, text,
          ...(picture && picture.length < 4_000_000 ? { attachments: [{ filename: "factory-door-pro-screen.png", content: picture }] } : {}) }) });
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

    // ---------------- Final Measure: the draft drawings ----------------
    if (action === "draft_links") {
      const token = (req.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "");
      const orderId = String(body.order_id ?? "");
      if (!token || !orderId) return json({ error: "Sign in again" }, 401);
      const can = await fetch(`${url}/rest/v1/rpc/can_see_prld_robot`, {
        method: "POST", headers: { apikey: anon || service, Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
        body: JSON.stringify({ p_order: orderId }) });
      if (!can.ok || (await can.json()) !== true) return json({ error: "Not allowed on this order" }, 403);
      const r = await rest(`prld_robot_runs?order_id=eq.${encodeURIComponent(orderId)}&stage=eq.1&ok=is.true&drafts=not.is.null` +
        `&select=drafts,prld_path,at&order=at.desc&limit=1`);
      const run = r.ok ? (await r.json())[0] : null;
      const links = [];
      for (const d of (run?.drafts ?? [])) {
        const s = await fetch(`${url}/storage/v1/object/sign/${BUCKET}/${encodeURI(String(d.path))}`,
          { method: "POST", headers: svc({ "Content-Type": "application/json" }), body: JSON.stringify({ expiresIn: 3600 }) });
        if (s.ok) links.push({ door: d.door, name: d.name, url: `${url}/storage/v1${(await s.json()).signedURL}` });
      }
      return json({ ok: true, at: run?.at ?? null, prld_path: run?.prld_path ?? null, links });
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
      // catch ups already done from the Cutting screen count as stage 2 done
      // (same PDFs), when they finished after the PRLD came in
      const accIds = orders.map((o) => Number(o.access_order_id)).filter((n) => n > 0);
      let doneReqs: { access_order_id: number; done_at: string }[] = [];
      if (accIds.length) {
        const dr = await rest(`prld_robot_requests?ok=is.true&access_order_id=in.(${accIds.join(",")})&select=access_order_id,done_at`);
        if (dr.ok) doneReqs = await dr.json();
      }
      // Grinyer orders: finals once the office accepted the order into the
      // live Access (a TEST write never counts)
      const gIds = orders.filter((o) => o.fromJob).map((o) => o.id);
      let accepted: { order_id: string; done_at: string; result?: { target?: string } | null }[] = [];
      if (gIds.length) {
        const aw = await rest(`access_write_jobs?status=eq.written&order_id=in.(${gIds.join(",")})&select=order_id,done_at,result`);
        if (aw.ok) accepted = (await aw.json()).filter((a: { result?: { target?: string } | null }) => (a.result?.target ?? "live") !== "test");
      }
      const jobs = [];
      for (const o of orders) {
        const prld = (o.files ?? []).filter((f) => f.kind === "prld")
          .sort((a, b) => String(a.at ?? "").localeCompare(String(b.at ?? ""))).pop();
        if (!prld || String(prld.at ?? "") < from) continue;
        const stages: number[] = [];
        if (o.fromJob) stages.push(1);
        const inAccess = o.fromJob
          ? accepted.some((a) => a.order_id === o.id && String(a.done_at ?? "") >= String(prld.at ?? ""))
          : Number(o.access_order_id) > 0 && IN_ACCESS_STATUSES.includes(o.status);
        const byButton = doneReqs.some((d) => Number(d.access_order_id) === Number(o.access_order_id) &&
          String(d.done_at ?? "") >= String(prld.at ?? ""));
        if ((STAGE2_STATUSES.includes(o.status) || inAccess) && !byButton) stages.push(2);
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
      // catch ups asked for from the Cutting screen
      const requests = [];
      const qr = await rest(`prld_robot_requests?done_at=is.null&tries=lt.${MAX_TRIES}&order=requested_at&limit=50` +
        `&select=id,access_order_id,order_no,client,tries`);
      if (qr.ok) {
        for (const q of await qr.json()) {
          const pr = await rest(`dealer_orders?access_order_id=eq.${Number(q.access_order_id)}` +
            `&files=cs.${encodeURIComponent('[{"kind":"prld"}]')}&select=id,order_ref,files&order=created_at.desc&limit=1`);
          const po: Order[] = pr.ok ? await pr.json() : [];
          const prld = (po[0]?.files ?? []).filter((f) => f.kind === "prld")
            .sort((a, b) => String(a.at ?? "").localeCompare(String(b.at ?? ""))).pop();
          let prldUrl = "";
          if (prld) {
            const s = await fetch(`${url}/storage/v1/object/sign/${BUCKET}/${encodeURI(prld.path)}`,
              { method: "POST", headers: svc({ "Content-Type": "application/json" }), body: JSON.stringify({ expiresIn: 3600 }) });
            if (s.ok) prldUrl = `${url}/storage/v1${(await s.json()).signedURL}`;
          }
          requests.push({ request_id: q.id, access_order_id: q.access_order_id, order_no: q.order_no, client: q.client,
            tries: q.tries, order_id: po[0]?.id ?? null, order_ref: po[0]?.order_ref ?? null,
            prld_name: prld?.name ?? null, prld_path: prld?.path ?? null, prld_url: prldUrl });
        }
      }
      return json({ ok: true, jobs, requests });
    }

    if (action === "request_done") {
      const id = Number(body.request_id);
      if (!id) return json({ error: "request_id" }, 400);
      const g = await rest(`prld_robot_requests?id=eq.${id}&select=id,order_no,client,tries`);
      const q = g.ok ? (await g.json())[0] : null;
      if (!q) return json({ error: "No such request" }, 404);
      const ok = body.ok === true;
      const tries = Number(q.tries ?? 0) + 1;
      const giveUp = !ok && tries >= MAX_TRIES;
      const row = { tries, ok, message: String(body.message ?? "").slice(0, 2000) || null,
        folder: String(body.folder ?? "") || null, pdfs: body.pdfs == null ? null : Number(body.pdfs),
        done_at: ok || giveUp ? new Date().toISOString() : null };
      const u = await rest(`prld_robot_requests?id=eq.${id}`, { method: "PATCH", headers: { Prefer: "return=minimal" }, body: JSON.stringify(row) });
      if (!u.ok) return json({ error: `Could not note the result: ${u.status} ${await u.text()}` }, 500);
      let emailed = false;
      if (giveUp) emailed = await alert({ ...row, stage: 3 }, `job ${q.order_no ?? ""} ${q.client ?? ""}`.trim(), String(body.picture ?? ""));
      return json({ ok: true, emailed });
    }

    if (action === "report") {
      const orderId = String(body.order_id ?? "");
      const stage = Number(body.stage);
      if (!orderId || ![1, 2].includes(stage)) return json({ error: "order_id and stage 1 or 2" }, 400);
      const ok = body.ok === true;
      let xmlPath: string | null = null;
      let drafts: { door: string; name: string; path: string }[] | null = null;
      const back: { door: string; name: string; data: string }[] = [];
      // the final XML of a Grinyer order goes on the order (Andrew 24 Dec:
      // the final XML comes from the portal order, never from the first PRLD)
      if (ok && stage === 2 && body.xml) {
        const o = await getOrder(orderId);
        if (!o) return json({ error: "That order is no longer in the portal" }, 404);
        if (o.form?.fromJob) {
          const entry = await attach(o, safeName(String(body.xml_name ?? "measurements.xml")), b64ToBytes(String(body.xml)),
            "text/xml", "proliner", "PRLD robot (Factory Door Pro, final)");
          xmlPath = entry.path;
        }
      }
      if (ok && stage === 1) {
        const o = await getOrder(orderId);
        if (!o) return json({ error: "That order is no longer in the portal" }, 404);
        const list = Array.isArray(body.drafts) ? body.drafts as { door?: string; data?: string }[] : [];
        if (!list.length) return json({ error: "No draft drawings sent" }, 400);
        const when = new Date();
        const label = `DRAFT from the final measure ${when.toISOString().slice(0, 10)}. Not for manufacturing. ` +
          "The final drawings are made from the order.";
        const dir = `${o.dealer_id}/drafts/${o.id}/${when.getTime()}`;
        drafts = [];
        for (const d of list) {
          const door = String(d.door ?? "").replace(/[^\w ]+/g, "").slice(0, 12) || String(drafts.length + 1);
          const stamped = await stampDraft(b64ToBytes(String(d.data ?? "")), label);
          const name = `${door} DRAFT.pdf`;
          const path = `${dir}/${name}`;
          const up = await store(path, { method: "POST", headers: { "Content-Type": "application/pdf" }, body: stamped });
          if (!up.ok) return json({ error: `Could not keep draft ${name}: ${up.status} ${await up.text()}` }, 500);
          drafts.push({ door, name, path });
          back.push({ door, name, data: bytesToB64(stamped) });
        }
        // the drafts of earlier runs leave the bucket (the newest only is shown)
        const old = await rest(`prld_robot_runs?order_id=eq.${o.id}&stage=eq.1&drafts=not.is.null&select=drafts`);
        if (old.ok) for (const r of await old.json()) for (const d of (r.drafts ?? [])) {
          try { await store(String(d.path), { method: "DELETE" }); } catch { /* gone */ }
        }
      }
      const row = {
        order_id: orderId, stage, prld_path: String(body.prld_path ?? "") || null, ok,
        message: String(body.message ?? "").slice(0, 2000) || null,
        folder: String(body.folder ?? "") || null, project: String(body.project ?? "") || null,
        xml_path: xmlPath, pdfs: body.pdfs == null ? null : Number(body.pdfs), drafts,
      };
      const ins = await rest("prld_robot_runs", { method: "POST", headers: { Prefer: "return=minimal" }, body: JSON.stringify(row) });
      if (!ins.ok) return json({ error: `Could not note the run: ${ins.status} ${await ins.text()}` }, 500);
      // the last try on this PRLD failed: the robot stops trying it, so tell Andrew
      let emailed = false;
      if (!ok && Number(body.tries ?? 0) + 1 >= MAX_TRIES) emailed = await alert(row, String(body.order_ref ?? ""), String(body.picture ?? ""));
      return json({ ok: true, xml_path: xmlPath, emailed, drafts: back });
    }

    return json({ error: "Unknown action" }, 400);
  } catch (e) {
    console.log("prld-robot failed:", (e as Error)?.message ?? e);
    return json({ error: (e as Error)?.message ?? String(e) }, 500);
  }
});
