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

    return json({ error: "Unknown action" }, 400);
  } catch (e) {
    console.log("failed:", (e as Error)?.message ?? e);
    return json({ error: (e as Error)?.message ?? "Something went wrong" }, 500);
  }
});
