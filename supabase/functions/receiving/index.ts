// Supabase Edge Function: receiving   (Tools 3.37, 20 Dec 2026)
//
// Andrew, 20 Dec 2026: shop staff photograph the supplier's packing slip
// (Elmira Door + Trim) on a phone; the slip is read, the order matched,
// and received doors go to Received in Access. Needs sql/receiving.sql.
//
// Two kinds of caller:
//
//  1. The Receiving page (a signed in admin or shop login, its own token):
//     { "action": "read",  "image": "<base64 jpeg>" }
//        keeps the photo in the private bucket recv-slips and reads it with
//        Google Gemini (GEMINI_API_KEY, the same key as Before And After).
//        Answers { photo, read: { supplier, slip_no, slip_date, po, job_tag,
//        lines: [{ ordered, invoiced, description, thickness, width, height }] } }
//     { "action": "photo", "path": "2026-12-20/....jpg" }   a one hour link
//     { "action": "damage_photo", "order": 4952, "panel": 9011, "door": "Door 1A",
//       "note": "...", "slip_no": "518935", "supplier": "Concept SGA", "image": "<base64 jpeg>" }
//        Andrew 20 Dec: a door that arrived damaged gets photos in CompanyCam.
//        The project: recv_ccam for the order, else a CompanyCam project at the
//        Grinyer customer's street with their last name (the one the
//        Quotation Utility made), or for a dealer order one named like
//        "CDC Mukhopadhyaya 1110"; else a new one. Secret COMPANYCAM_TOKEN.
//     { "action": "damage_email", "slip": 12 }
//        after Receive: one email per slip to Ashley and Andrew (secret
//        RECV_DAMAGE_TO overrides; RESEND_API_KEY, from RECV_DAMAGE_FROM or
//        ORDER_EMAIL_FROM) with every damaged door, its note and the CompanyCam link.
//
//  2. The server program (powershell/gidc-receiving-sync.ps1), header
//     x-gidc-key = KPI_IMPORT_KEY like every other sync:
//     { "action": "heartbeat" }
//     { "action": "load", "orders": [ ... ] }    every open Access order
//     { "action": "pending" }                    slips to write into Access
//     { "action": "report", "results": [ ... ] } what was written
//
// It never touches Access. The server takes the pending slips, saves them on
// its own disk, and writes Access locally (Andrew, 16 Dec 2026).
//
// Deploy: named exactly receiving. Verify JWT ON works (the page sends its
// token, the server sends the publishable key, like cutting-sync).
// Optional secret GEMINI_VISION_MODEL picks the reading model first.

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-gidc-key",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const BUCKET = "recv-slips";
const MAX_ORDERS = 3000;
const MAX_IMAGE = 12 * 1024 * 1024;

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
const b64 = (u: Uint8Array) => { let s = ""; for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode(...u.subarray(i, i + 0x8000)); return btoa(s); };
const mimeOf = (u: Uint8Array) => u[0] === 0x89 && u[1] === 0x50 ? "image/png" : u[0] === 0x52 && u[1] === 0x49 ? "image/webp" : "image/jpeg";
const clean = (s: unknown, n = 200) => String(s ?? "").replace(/\s+/g, " ").trim().slice(0, n);

const READ_PROMPT = [
  "This is a photo of a supplier's PACKING SLIP for interior doors, delivered to Grinyer Interior Doors.",
  "Read it exactly as printed. Do not guess anything that is not on the paper. Ignore stamps such as INVOICED IN FULL.",
  "Answer with JSON only, in this shape:",
  '{"supplier":"Elmira Door + Trim","slip_no":"32161","slip_date":"2026-07-10","po":"CDC MUKHOPADHYAYA 1110","job_tag":"",',
  ' "lines":[{"ordered":6,"invoiced":6,"description":"Door 1-3/8 x 2/4 x 8/0 1-Panel Primed Shaker #8401"}]}',
  "po is the P.O. No. box, word for word. slip_no is the Packing Slip #. job_tag is the Job Tag box (often empty).",
  "lines: one entry per printed line in the order shown, including lines that are not doors (for example tax or freight lines).",
  "ordered is the number in the Ordered column on that line, invoiced the number in the Invoiced (or Shipped) column on that line.",
  "If a column is blank on a line, use null for it. A back ordered line has a smaller invoiced number than ordered, or a Back Order column: read it as printed.",
  "description is the whole description text of the line, exactly as printed, including sizes like 1-3/8 x 2/4 x 8/0 and the style.",
].join("\n");

async function readSlip(key: string, img: Uint8Array) {
  const tried: string[] = [];
  // the image model last: it is the one Before And After proved this key can use
  const models = [Deno.env.get("GEMINI_VISION_MODEL") ?? "", "gemini-3.8-flash", "gemini-3.6-flash", "gemini-2.5-flash",
    Deno.env.get("GEMINI_IMAGE_MODEL") ?? "gemini-3.1-flash-image"].filter((m, i, a) => m && a.indexOf(m) === i);
  for (const m of models) {
    const r = await call(`read the slip (${m})`, `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(m)}:generateContent`, {
      method: "POST", headers: { "x-goog-api-key": key, "Content-Type": "application/json" },
      body: JSON.stringify({
        contents: [{ parts: [{ text: READ_PROMPT }, { inline_data: { mime_type: mimeOf(img), data: b64(img) } }] }],
        generationConfig: /image/i.test(m) ? { responseModalities: ["TEXT"], temperature: 0 } : { responseMimeType: "application/json", temperature: 0 },
      }),
    }, 60_000).catch((e) => { tried.push(`${m}: ${(e as Error).message}`); return null; });
    if (!r) continue;
    const j = await r.json().catch(() => ({}));
    if (!r.ok) { tried.push(`${m}: Google said ${r.status} ${clean(j?.error?.message, 120)}`); continue; }
    const text = (j?.candidates?.[0]?.content?.parts ?? []).filter((p: { thought?: boolean }) => !p.thought).map((p: { text?: string }) => p.text ?? "").join("");
    console.log(`reader ${m} said: ${clean(text, 800)}`);
    const m1 = /\{[\s\S]*\}/.exec(text);
    try {
      const f = JSON.parse(m1 ? m1[0] : text);
      const num = (v: unknown) => v === null || v === undefined || v === "" ? null : (isFinite(Number(v)) ? Number(v) : null);
      const lines = (Array.isArray(f?.lines) ? f.lines : []).slice(0, 80).map((l: Record<string, unknown>) => ({
        ordered: num(l.ordered), invoiced: num(l.invoiced ?? l.shipped), description: clean(l.description, 200),
      })).filter((l: { description: string }) => l.description);
      return { model: m, supplier: clean(f?.supplier, 80), slip_no: clean(f?.slip_no, 40), slip_date: clean(f?.slip_date, 40),
               po: clean(f?.po, 120), job_tag: clean(f?.job_tag, 120), lines };
    } catch { tried.push(`${m}: answer was not readable: ${clean(text, 120)}`); }
  }
  throw new Error(tried.join(" | ") || "the slip reader did not answer");
}

// ---- damaged doors (Andrew 20 Dec 2026) ---------------------------------------
const CC = "https://api.companycam.com/v2";
const EMAIL = /^[^\s@,;<>]+@[^\s@,;<>]+\.[^\s@,;<>]+$/;
const norm = (v: unknown) => String(v ?? "").toLowerCase().replace(/[^a-z0-9]+/g, "");
const street = (v: unknown) => norm(String(v ?? "").toLowerCase().split(",")[0]
  .replace(/\b(street|st)\b\.?/g, "st").replace(/\b(avenue|ave)\b\.?/g, "ave").replace(/\b(road|rd)\b\.?/g, "rd")
  .replace(/\b(drive|dr)\b\.?/g, "dr").replace(/\b(crescent|cres|cr)\b\.?/g, "cres").replace(/\b(court|crt|ct)\b\.?/g, "ct")
  .replace(/\b(boulevard|blvd)\b\.?/g, "blvd").replace(/\b(place|pl)\b\.?/g, "pl").replace(/\b(circle|cir)\b\.?/g, "cir"));
const words = (v: unknown) => String(v ?? "").toLowerCase().split(/[^a-z0-9']+/).map((w) => w.replace(/'/g, "")).filter((w) => w.length >= 2);
type Order = { access_order_id: number; order_no?: string; last_name?: string; first_name?: string; address1?: string; client?: string };
const isDealer = (o: Order) => /^[A-Z]{2,4}\s+\S/.test(String(o.last_name ?? "").trim()) && /^\d+[A-Za-z]?$/.test(String(o.first_name ?? "").trim());
const projectName = (o: Order) => isDealer(o) ? `${clean(o.last_name)} ${clean(o.first_name)}` : [clean(o.first_name), clean(o.last_name)].filter(Boolean).join(" ");
const esc = (s: unknown) => String(s ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]!));

async function readOrder(url: string, admin: Record<string, string>, id: number): Promise<Order | null> {
  const r = await call("the order", `${url}/rest/v1/recv_orders?select=access_order_id,order_no,last_name,first_name,address1,client&access_order_id=eq.${id}`, { headers: admin });
  return r.ok ? ((await r.json().catch(() => []))[0] ?? null) : null;
}

async function ccProject(o: Order, url: string, admin: Record<string, string>, head: (who?: string) => Record<string, string>, who?: string) {
  const got = await call("our link", `${url}/rest/v1/recv_ccam?select=project_id,project_url&access_order_id=eq.${o.access_order_id}`, { headers: admin });
  const have = got.ok ? (await got.json().catch(() => []))[0] : null;
  if (have?.project_id) return { id: String(have.project_id), url: String(have.project_url ?? ""), how: "already linked" };
  const name = projectName(o), dealer = isDealer(o);
  let found: { id?: string; project_url?: string } | undefined, how = "";
  const q = dealer ? name : String(o.address1 ?? "").split(",")[0].trim();
  if (q) {
    const s = await call("search companycam", `${CC}/projects?per_page=50&query=${encodeURIComponent(q)}`, { headers: head() });
    const list = s.ok ? await s.json().catch(() => []) : [];
    found = (Array.isArray(list) ? list : []).find((p: { name?: string; address?: { street_address_1?: string } }) => {
      if (dealer) return norm(p.name) === norm(name);
      const mine = street(o.address1), theirs = street(p.address?.street_address_1);
      const last = words(o.last_name), pn = new Set(words(p.name));
      return !!mine && mine === theirs && last.length > 0 && last.every((w) => pn.has(w));
    });
    if (found?.id) how = "found in CompanyCam";
  }
  if (!found?.id) {
    const project: Record<string, unknown> = { name };
    if (!dealer && o.address1) project.address = { street_address_1: clean(String(o.address1).split(",")[0], 120), state: "ON", country: "CA" };
    const send = (w?: string) => call("create project", `${CC}/projects`, { method: "POST", headers: head(w), body: JSON.stringify({ project }) });
    let c = await send(who);
    if (!c.ok && c.status >= 400 && c.status < 500 && c.status !== 401) c = await send();
    if (!c.ok) throw new Error(c.status === 401 ? "CompanyCam did not accept the token" : `CompanyCam would not make the project (${c.status})`);
    found = await c.json().catch(() => undefined);
    if (!found?.id) throw new Error("CompanyCam made no project");
    how = "created";
  }
  const pid = String(found.id), purl = String(found.project_url ?? `https://app.companycam.com/projects/${pid}`);
  await call("save our link", `${url}/rest/v1/recv_ccam?on_conflict=access_order_id`, {
    method: "POST", headers: { ...admin, Prefer: "resolution=ignore-duplicates" },
    body: JSON.stringify({ access_order_id: o.access_order_id, project_id: pid, project_url: purl, how }),
  });
  return { id: pid, url: purl, how };
}

async function damagePhoto(b: Record<string, unknown>, user: { id: string; email?: string }, url: string, admin: Record<string, string>, service: string) {
  const token = Deno.env.get("COMPANYCAM_TOKEN") ?? "";
  if (!token) return json({ error: "CompanyCam is not set up yet. Add COMPANYCAM_TOKEN in Supabase.", setup: true }, 400);
  const o = await readOrder(url, admin, Number(b.order));
  if (!o) return json({ error: "That order is not on the open order list" }, 404);
  let img: Uint8Array;
  try { img = Uint8Array.from(atob(String(b.image ?? "").replace(/^data:[^,]*,/, "").replace(/\s+/g, "")), (c) => c.charCodeAt(0)); }
  catch { return json({ error: "The photo did not arrive" }, 400); }
  if (img.length < 1000 || img.length > MAX_IMAGE) return json({ error: "The photo is empty or too big" }, 413);
  if (img[0] !== 0xff || img[1] !== 0xd8) return json({ error: "That is not a JPEG photo" }, 400);
  const who = EMAIL.test(String(user.email ?? "")) ? String(user.email) : undefined;
  const head = (w?: string) => ({ Authorization: `Bearer ${token}`, "Content-Type": "application/json", Accept: "application/json", ...(w ? { "X-CompanyCam-User": w } : {}) });
  const proj = await ccProject(o, url, admin, head, who);

  const path = `damage/${new Date().toISOString().slice(0, 10)}/${crypto.randomUUID()}.jpg`;
  const up = await call("keep the photo", `${url}/storage/v1/object/${BUCKET}/${path}`, {
    method: "POST", headers: { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "image/jpeg" }, body: img,
  }, 60000);
  if (!up.ok) return json({ error: "The photo could not be stored", retry: true }, 500);
  const sg = await call("link for companycam", `${url}/storage/v1/object/sign/${BUCKET}/${path}`, { method: "POST", headers: admin, body: JSON.stringify({ expiresIn: 86400 }) });
  const signed = sg.ok ? (await sg.json().catch(() => ({})))?.signedURL : "";
  if (!signed) return json({ error: "The photo link could not be made", retry: true }, 500);
  const uri = `${url}/storage/v1${String(signed).startsWith("/") ? "" : "/"}${signed}`;
  const door = clean(b.door, 40), note = clean(b.note, 300);
  const slip = [clean(b.supplier, 60), b.slip_no ? `slip ${clean(b.slip_no, 40)}` : ""].filter(Boolean).join(" ");
  const description = [`Damaged on delivery: ${door || "door"}`, note, slip, o.order_no ? `Job ${o.order_no}` : ""].filter(Boolean).join(", ");
  const post = (w?: string, d = description) => call("add the photo", `${CC}/projects/${encodeURIComponent(proj.id)}/photos`, {
    method: "POST", headers: head(w), body: JSON.stringify({ photo: { uri, captured_at: Math.floor(Date.now() / 1000), description: d, tags: ["Damaged", "Receiving"] } }),
  });
  let p = await post(who);
  if (!p.ok && who && p.status >= 400 && p.status < 500 && p.status !== 401 && p.status !== 404) p = await post(undefined, `${description} (taken by ${user.email ?? "shop"})`);
  if (!p.ok && p.status === 404) {   // the project was deleted in CompanyCam: forget it, the next photo makes a new one
    await call("forget the link", `${url}/rest/v1/recv_ccam?access_order_id=eq.${o.access_order_id}`, { method: "DELETE", headers: admin });
  }
  if (!p.ok) return json({ error: `CompanyCam would not take the photo (${p.status})`, retry: p.status >= 500 || p.status === 404 || p.status === 429 }, 502);
  const ph = await p.json().catch(() => ({}));
  await call("note the photo", `${url}/rest/v1/recv_photos`, {
    method: "POST", headers: admin,
    body: JSON.stringify({ access_order_id: o.access_order_id, panel_id: Number(b.panel) || null, door, note, cc_project: proj.id, cc_photo: String(ph?.id ?? ""), taken_by: user.id }),
  });
  return json({ ok: true, project: proj.id, url: proj.url, how: proj.how, photo: ph?.id ?? null });
}

async function damageEmail(b: Record<string, unknown>, url: string, admin: Record<string, string>) {
  const key = Deno.env.get("RESEND_API_KEY") ?? "";
  if (!key) return json({ error: "No sending account is set up yet. Add RESEND_API_KEY in Supabase." }, 400);
  const sid = Number(b.slip);
  if (!Number.isInteger(sid) || sid <= 0) return json({ error: "Which slip?" }, 400);
  const sr = await call("the slip", `${url}/rest/v1/recv_slips?select=*&id=eq.${sid}`, { headers: admin });
  const s = sr.ok ? (await sr.json().catch(() => []))[0] : null;
  if (!s) return json({ error: "That slip is not there" }, 404);
  if (s.emailed_at) return json({ ok: true, already: true });
  const dr = await call("damaged doors", `${url}/rest/v1/recv_damaged?select=door,description,note,panel_id&slip_id=eq.${sid}&order=door`, { headers: admin });
  const dmg = (dr.ok ? await dr.json().catch(() => []) : []) as { door?: string; description?: string; note?: string; panel_id: number }[];
  if (!dmg.length) return json({ ok: true, nothing: true });
  const cr = await call("companycam link", `${url}/rest/v1/recv_ccam?select=project_url&access_order_id=eq.${s.access_order_id}`, { headers: admin });
  const cc = cr.ok ? (await cr.json().catch(() => []))[0]?.project_url ?? "" : "";
  const pr = await call("photos", `${url}/rest/v1/recv_photos?select=panel_id&access_order_id=eq.${s.access_order_id}`, { headers: admin });
  const photos = (pr.ok ? await pr.json().catch(() => []) : []) as { panel_id: number }[];
  const nPh = (pid: number) => photos.filter((p) => p.panel_id === pid).length;
  const when = new Date(s.received_at).toLocaleString("en-CA", { timeZone: "America/Toronto", dateStyle: "medium", timeStyle: "short" });
  const head = `${dmg.length} Damaged Door${dmg.length > 1 ? "s" : ""}`;
  const subject = `Damaged on Delivery: ${dmg.map((d) => d.door).filter(Boolean).join(", ")}, Job ${s.order_no ?? ""} ${s.client ?? ""}`.slice(0, 200);
  const rows: [string, string][] = [
    ["Job", `${s.order_no ?? ""} ${s.client ?? ""}`.trim()],
    ["Supplier", [s.supplier, s.slip_no ? `Packing Slip ${s.slip_no}` : ""].filter(Boolean).join(", ") || "not read"],
    ["P.O.", s.po ?? ""],
    ["Received by", `${s.received_by_name ?? ""}, ${when}`],
  ];
  const tr = (k: string, v: string) => `<tr><td style="padding:6px 14px 6px 0;color:#6E6E76;font-size:13px;white-space:nowrap;vertical-align:top">${esc(k)}</td><td style="padding:6px 0;font-size:15px">${esc(v)}</td></tr>`;
  const doorRows = dmg.map((d) => `<tr><td style="padding:8px 14px 8px 0;font-weight:700;vertical-align:top;white-space:nowrap">${esc(d.door)}</td><td style="padding:8px 0;font-size:14px">${esc(d.description)}${d.note ? `<br><b>${esc(d.note)}</b>` : ""}<br><span style="color:#6E6E76">${nPh(d.panel_id)} photo${nPh(d.panel_id) === 1 ? "" : "s"}</span></td></tr>`).join("");
  const html = `<div style="font-family:-apple-system,Segoe UI,Roboto,Helvetica,Arial,sans-serif;max-width:620px;margin:0 auto"><div style="border:3px solid #C80000;border-radius:6px;padding:22px 24px">` +
    `<h1 style="font-size:21px;margin:0 0 6px;color:#C80000">${esc(head)} on Delivery</h1>` +
    `<p style="margin:0 0 16px;font-size:15px">Marked damaged on the Receiving screen. The door line goes to QC Failed in Access. Please order a replacement.</p>` +
    `<table style="border-collapse:collapse;width:100%">${rows.map(([k, v]) => tr(k, v)).join("")}</table>` +
    `<h2 style="font-size:16px;margin:18px 0 4px">Damaged Doors</h2><table style="border-collapse:collapse;width:100%">${doorRows}</table>` +
    (cc ? `<p style="margin:18px 0 0"><a href="${esc(cc)}" style="background:#17171A;color:#fff;padding:10px 16px;border-radius:6px;text-decoration:none;font-weight:700">See the Photos in CompanyCam</a></p>` : "") +
    `</div><p style="color:#8E8E99;font-size:12px;margin:14px 2px 0">Sent by the GIDC Receiving screen. Replying changes nothing.</p></div>`;
  const text = [`${head.toUpperCase()} ON DELIVERY`, "", "Marked damaged on the Receiving screen. The door line goes to QC Failed in Access. Please order a replacement.", "",
    ...rows.map(([k, v]) => `${(k + ":").padEnd(14)}${v}`), "", ...dmg.map((d) => `${d.door}: ${d.description ?? ""}${d.note ? ` (${d.note})` : ""}, ${nPh(d.panel_id)} photos`),
    ...(cc ? ["", `Photos: ${cc}`] : [])].join("\n");
  const from = Deno.env.get("RECV_DAMAGE_FROM") ?? Deno.env.get("ORDER_EMAIL_FROM") ?? "onboarding@resend.dev";
  const to = (Deno.env.get("RECV_DAMAGE_TO") ?? "ashley@grinyer.ca,andrew@grinyer.ca").split(/[,;\s]+/).filter((e) => EMAIL.test(e));
  const r = await call("resend", "https://api.resend.com/emails", {
    method: "POST", headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify({ from, to, subject, html, text }),
  });
  if (!r.ok) { console.log("resend said:", (await r.text()).slice(0, 300)); return json({ error: "The email could not be sent", retry: true }, 502); }
  await call("mark emailed", `${url}/rest/v1/recv_slips?id=eq.${sid}`, { method: "PATCH", headers: admin, body: JSON.stringify({ emailed_at: new Date().toISOString() }) });
  return json({ ok: true, sent: to.length });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL") ?? "";
    const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    if (!url || !service || !anon) return json({ error: "This function cannot see its own environment." }, 500);
    let b: Record<string, unknown>;
    try { b = await req.json(); } catch { return json({ error: "Bad request" }, 400); }
    const action = String(b.action ?? "");
    const admin = { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "application/json" };
    const rpc = async (fn: string, args: unknown) => {
      const r = await call(fn, `${url}/rest/v1/rpc/${fn}`, { method: "POST", headers: admin, body: JSON.stringify(args) });
      const text = await r.text();
      if (!r.ok) throw new Error(`${fn} refused: ${text.slice(0, 300)}`);
      return text ? JSON.parse(text) : null;
    };

    // ---- the server program ------------------------------------------------
    const given = req.headers.get("x-gidc-key") ?? "";
    if (given) {
      const secret = Deno.env.get("KPI_IMPORT_KEY") ?? "";
      if (!secret) return json({ error: "No import key is set up yet. Add KPI_IMPORT_KEY under Edge Functions, Secrets." }, 400);
      if (!sameSecret(given, secret)) return json({ error: "Not allowed" }, 401);
      if (action === "heartbeat") return json(await rpc("recv_load", { p_orders: null }));
      if (action === "load") {
        if (!Array.isArray(b.orders)) return json({ error: "orders must be a list" }, 400);
        const orders = (b.orders as Record<string, unknown>[]).filter((o) => Number.isInteger(Number(o.order_id)) && Number(o.order_id) > 0 && Array.isArray(o.lines));
        if (orders.length > MAX_ORDERS) return json({ error: `At most ${MAX_ORDERS} orders` }, 413);
        return json(await rpc("recv_load", { p_orders: orders }));
      }
      if (action === "pending") return json({ slips: await rpc("recv_pending", {}) });
      if (action === "report") {
        if (!Array.isArray(b.results)) return json({ error: "results must be a list" }, 400);
        return json(await rpc("recv_report", { p_results: b.results }));
      }
      return json({ error: "Unknown action" }, 400);
    }

    // ---- a signed in person -------------------------------------------------
    const auth = req.headers.get("Authorization") ?? "";
    const asCaller = { apikey: anon, Authorization: auth, "Content-Type": "application/json" };
    const me = auth ? await call("who is calling", `${url}/auth/v1/user`, { headers: asCaller }) : null;
    const user = me && me.ok ? await me.json().catch(() => null) : null;
    if (!user?.id) return json({ error: "Not signed in" }, 401);
    const can = await call("may they", `${url}/rest/v1/rpc/can_use_receiving`, { method: "POST", headers: asCaller, body: "{}" });
    if (!can.ok || (await can.json().catch(() => false)) !== true) return json({ error: "Receiving is for admin and shop logins only." }, 403);

    if (action === "read") {
      const key = Deno.env.get("GEMINI_API_KEY") ?? "";
      if (!key) return json({ error: "Add GEMINI_API_KEY in Supabase first", setup: true }, 400);
      let img: Uint8Array;
      try { img = Uint8Array.from(atob(String(b.image ?? "").replace(/^data:[^,]*,/, "")), (c) => c.charCodeAt(0)); }
      catch { return json({ error: "The photo did not arrive" }, 400); }
      if (img.length < 1000 || img.length > MAX_IMAGE) return json({ error: "The photo is empty or too big" }, 413);
      const day = new Date().toISOString().slice(0, 10);
      const path = `${day}/${crypto.randomUUID()}.${mimeOf(img) === "image/png" ? "png" : "jpg"}`;
      const up = await call("keep the photo", `${url}/storage/v1/object/${BUCKET}/${path}`, {
        method: "POST", headers: { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": mimeOf(img) }, body: img,
      }, 60000);
      const kept = up.ok ? path : "";
      if (!up.ok) console.log("photo not kept:", (await up.text()).slice(0, 200));
      const read = await readSlip(key, img);
      return json({ photo: kept, read });
    }

    if (action === "photo") {
      const path = String(b.path ?? "");
      if (!/^\d{4}-\d{2}-\d{2}\/[0-9a-f-]{36}\.(jpg|png)$/.test(path)) return json({ error: "path" }, 400);
      const r = await call("link", `${url}/storage/v1/object/sign/${BUCKET}/${path}`, { method: "POST", headers: admin, body: JSON.stringify({ expiresIn: 3600 }) });
      const j = await r.json().catch(() => ({}));
      if (!r.ok || !j.signedURL) return json({ error: "No photo" }, 404);
      return json({ url: `${url}/storage/v1${j.signedURL}` });
    }

    if (action === "damage_photo") return await damagePhoto(b, user, url, admin, service);
    if (action === "damage_email") return await damageEmail(b, url, admin);

    return json({ error: "Unknown action" }, 400);
  } catch (e) {
    console.log("failed:", (e as Error)?.message ?? e);
    return json({ error: (e as Error)?.message ?? "Something went wrong" }, 500);
  }
});
