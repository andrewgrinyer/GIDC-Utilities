// Supabase Edge Function: installer
//
// Installer App, Tools 3.113 (Andrew 22 and 23 Dec 2026). Everything the
// installer app and the office view do that needs a key the page must
// never hold: Titan GPS truck positions, drive times with traffic, the
// customer's On Our Way email with a live tracking link, the running late
// and checklist emails to the office, door photos to CompanyCam, and the
// customer's signature.
//
// One "action" per call:
//   positions   the four trucks' last positions. Asks Titan again only when
//               the last answer is a minute old, so ten phones looking at
//               once still make one Titan call a minute (Andrew: "fine").
//   eta         drive times for a list of legs ({from, to, at}). Google
//               Routes with traffic (TRAFFIC_AWARE_OPTIMAL and a departure
//               time, which is what gives the predicted traffic), kept 10
//               minutes. Without GOOGLE_MAPS_KEY it says so, and the app
//               falls back to its own estimate, marked as one.
//   on_way      the installer is leaving for a job: makes the customer's
//               private tracking link (ends on arrival or after 6 hours)
//               and emails it, once per job. HELD (no email) unless the
//               secret CUSTOMER_EMAILS is on (Andrew 23 Dec: not while testing).
//   late        running late: logs it and emails the office, who call the
//               next customer.
//   problem     a Problem on the morning vehicle check, or leaving short.
//   photo       one door photo (outside or inside) into the customer's
//               CompanyCam project, labelled with the door number and
//               location.
//   signoff     the customer's signature and ticks; marks the job done and
//               records Paid In Full, which the Thank You email waits on.
//
// Roles are an allowlist: admin, user, installer (can_use_installer()).
//
// Deploy:  named exactly installer, Verify JWT ON. Needs sql/installer.sql
//          (and sql/companycam.sql for the CompanyCam project links).
//
// Secrets (Edge Functions, Secrets):
//   RESEND_API_KEY      already set
//   COMPANYCAM_TOKEN    already set
//   GOOGLE_MAPS_KEY     NEW, a Google Maps Platform key with Routes API on
//   TITAN_ACCESS_KEY    NEW, from Titan GPS, username menu, API Keys
//   TITAN_TOKEN         NEW, the token beside it
//   TITAN_API_URL       optional (default .../api/v2/current-locations)
//   SHOP_ADDRESS        optional, where the trucks leave from (default the
//                       shop, 1177 Franklin Blvd, Cambridge: Andrew 23 Dec)
//   TRUCK_CHANGE_TO     optional, who hears of a truck change (default
//                       Sanchita, from her People sign in, else the office)
//   INSTALL_OFFICE_TO   optional, who gets late and problem alerts (default
//                       info@grinyer.ca)
//   INSTALL_EMAIL_FROM  optional, falls back to ORDER_EMAIL_FROM
//   INSTALL_REPLY_TO    optional, default info@grinyer.ca
//   TRACK_PAGE_URL      optional, default https://dealers.gidc.ca/track.html
//
// No imports, on purpose, like the other functions.

import { CARE_GUIDE_NAME, CARE_GUIDE_PDF } from "./care-guide.ts";
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const DEADLINE_MS = 20000;
const ROLES = ["admin", "user", "installer"];
const CC = "https://api.companycam.com/v2";
const CC_BUCKET = "companycam-photos";
const SIGN_BUCKET = "install-signoffs";
const INVOICE_BUCKET = "order-invoices";
const CONTRACT_BUCKET = "signed-contracts";   // the Quotation Utility's signed PDFs   // owned by the QuickBooks thread (sql/order-invoices.sql)
const MAX_PHOTO_BYTES = 12 * 1024 * 1024;
const TRACK_HOURS = 6;
const TRUCKS = ["GMC 1", "GMC 2", "Ford", "Muffin"];
const EMAIL = /^[^\s@,;<>]+@[^\s@,;<>]+\.[^\s@,;<>]+$/;
const clean = (v: unknown, n = 200) => String(v ?? "").replace(/[\u0000-\u001f]+/g, " ").replace(/\s+/g, " ").trim().slice(0, n);
const esc = (v: unknown) => String(v ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]!));

async function call(what: string, url: string, init: RequestInit, ms = DEADLINE_MS) {
  const started = Date.now();
  const stop = new AbortController();
  const timer = setTimeout(() => stop.abort(), ms);
  try {
    const r = await fetch(url, { ...init, signal: stop.signal });
    console.log(`${what}: ${r.status} in ${Date.now() - started}ms`);
    return r;
  } catch (e) {
    const how = (e as Error)?.name === "AbortError" ? `gave up after ${ms}ms` : `failed: ${(e as Error)?.message ?? e}`;
    console.log(`${what}: ${how}`);
    throw new Error(`${what} ${how}`);
  } finally {
    clearTimeout(timer);
  }
}

type Job = {
  appt_id: number; day: string; starts_at: string; minutes: number | null; truck: string; kind: string | null;
  access_order_id: number | null; order_no: string | null; client: string | null; first_name: string | null;
  last_name: string | null; address: string | null; city: string | null; postal: string | null;
  phone: string | null; email: string | null; notes: string | null; team: string | null; phase?: string | null;
};
type Truck = { truck: string; titan_unit: string | null; lat: number | null; lng: number | null; speed_kmh: number | null;
  heading: number | null; located_at: string | null; polled_at: string | null; sample: boolean; share_url: string | null };

// ---------------------------------------------------------------------
// Titan GPS (Certified Tracking Solutions), matched to the Titan API
// Developer Docs 23 Dec 2026 (secure.certifiedtrackingsolutions.ca,
// titanapi_v1_swagger.json): GET /api/v2/current-locations, headers
// "Authorization: Access-Key <key>" and "Token: <token>", answer = a list
// of DeviceLocationExDTO (deviceName, deviceUnitNumber, esn, latitude,
// longitude, speedKph, headingDegrees, eventTimeUTC, odometerKm, ...).
// Limit 1 call per 15 seconds; we call at most once a minute.
// ---------------------------------------------------------------------
const pick = (o: Record<string, unknown>, names: string[]) => {
  for (const n of names) for (const k of Object.keys(o)) if (k.toLowerCase() === n.toLowerCase() && o[k] != null && o[k] !== "") return o[k];
  return undefined;
};
function readTitan(body: unknown): { unit: string; lat: number; lng: number; speed: number | null; heading: number | null; at: string | null; odo: number | null }[] {
  const rows: Record<string, unknown>[] = [];
  const walk = (v: unknown, depth: number) => {
    if (depth > 4 || v == null) return;
    if (Array.isArray(v)) { v.forEach((x) => walk(x, depth + 1)); return; }
    if (typeof v === "object") {
      const o = v as Record<string, unknown>;
      if (pick(o, ["latitude", "lat"]) != null && pick(o, ["longitude", "lng", "lon", "long"]) != null) rows.push(o);
      else Object.values(o).forEach((x) => walk(x, depth + 1));
    }
  };
  walk(body, 0);
  return rows.map((o) => ({
    unit: clean(pick(o, ["deviceName", "deviceUnitNumber", "unitName", "unit_name", "vehicleName", "vehicle_name", "name", "label", "unit", "unitId", "unit_id", "vehicleId", "id"]), 80),
    lat: Number(pick(o, ["latitude", "lat"])), lng: Number(pick(o, ["longitude", "lng", "lon", "long"])),
    speed: Number.isFinite(Number(pick(o, ["speed", "speedKph", "speed_kph"]))) ? Number(pick(o, ["speed", "speedKph", "speed_kph"])) : null,
    heading: Number.isFinite(Number(pick(o, ["headingDegrees", "heading", "direction", "bearing"]))) ? Number(pick(o, ["headingDegrees", "heading", "direction", "bearing"])) : null,
    odo: Number.isFinite(Number(pick(o, ["odometerKm", "odometer_km", "odometer"]))) && Number(pick(o, ["odometerKm", "odometer_km", "odometer"])) > 0 ? Number(pick(o, ["odometerKm", "odometer_km", "odometer"])) : null,
    at: (() => { const t = pick(o, ["eventTimeUTC", "timestamp", "dateTime", "date_time", "gpsTime", "gps_time", "time", "lastUpdate", "last_update"]); const d = t ? new Date(String(t)) : null; return d && !isNaN(+d) ? d.toISOString() : null; })(),
  })).filter((r) => Number.isFinite(r.lat) && Number.isFinite(r.lng) && Math.abs(r.lat) <= 90 && Math.abs(r.lng) <= 180);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL") ?? "";
    const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    if (!url || !anon || !service) return json({ error: "This function cannot see its own environment." }, 500);
    const auth = req.headers.get("Authorization") ?? "";
    const asCaller = { apikey: anon, Authorization: auth };
    const asService = { apikey: service, Authorization: `Bearer ${service}` };
    const sj = { ...asService, "Content-Type": "application/json" };

    let body: Record<string, unknown>;
    try { body = await req.json(); } catch { return json({ error: "Bad request" }, 400); }
    const action = String(body.action ?? "");

    // who is calling, and may they (an allowlist)
    const me = await call("who is calling", `${url}/auth/v1/user`, { headers: asCaller });
    const user = me.ok ? await me.json().catch(() => null) : null;
    if (!user?.id) return json({ error: "Not signed in" }, 401);
    const pr = await call("their role", `${url}/rest/v1/profiles?select=name,role,active&id=eq.${encodeURIComponent(user.id)}`, { headers: asService });
    const prof = (pr.ok ? await pr.json().catch(() => []) : [])[0] ?? {};
    if (!ROLES.includes(String(prof.role ?? "")) || prof.active === false) return json({ error: "This login cannot use the installer app" }, 403);
    const myName = clean(prof.name || user.email, 80);
    const myEmail = String(user.email ?? "").trim().toLowerCase();

    // Andrew 23 Dec: a manager Viewing As a truck, or Practising, sends nothing:
    // no emails, no tracking links, no CompanyCam, nothing saved. Reads still work.
    if (!["closet", "invoice", "signoff_test", "eta", "positions"].includes(action)) {
      const md = await call("their mode", `${url}/rest/v1/install_modes?select=mode&user_id=eq.${encodeURIComponent(user.id)}`, { headers: asService });
      const mode = md.ok ? ((await md.json().catch(() => [])) as { mode: string }[])[0]?.mode : undefined;
      if (mode) return json({ error: mode === "practice" ? "Practice: nothing was sent" : "View only: nothing was sent", mode }, 409);
    }

    const rest = (what: string, path: string, init: RequestInit = {}) =>
      call(what, `${url}/rest/v1/${path}`, { ...init, headers: { ...sj, ...(init.headers ?? {}) } });
    const one = async <T>(what: string, path: string): Promise<T | undefined> => {
      const r = await rest(what, path);
      return r.ok ? ((await r.json().catch(() => [])) as T[])[0] : undefined;
    };
    const jobOf = async (id: unknown) => {
      const n = Number(id);
      if (!Number.isInteger(n) || n <= 0) return undefined;
      return await one<Job>("the job", `install_jobs?appt_id=eq.${n}&select=*`);
    };
    const logEvent = async (j: Job, kind: string, detail: Record<string, unknown>, emailed: boolean) => {
      await rest("log the event", "install_events", { method: "POST", body: JSON.stringify({
        appt_id: j.appt_id, day: j.day, truck: j.truck, kind, detail, who: user.id, who_name: myName,
        emailed_at: emailed ? new Date().toISOString() : null }) });
    };
    const resend = Deno.env.get("RESEND_API_KEY") ?? "";
    const from = Deno.env.get("INSTALL_EMAIL_FROM") ?? Deno.env.get("ORDER_EMAIL_FROM") ?? "onboarding@resend.dev";
    const replyTo = Deno.env.get("INSTALL_REPLY_TO") ?? "info@grinyer.ca";
    const office = (Deno.env.get("INSTALL_OFFICE_TO") ?? "info@grinyer.ca").split(",").map((s) => s.trim()).filter((s) => EMAIL.test(s));
    const mail = async (to: string[], subject: string, html: string, attachments?: { filename: string; content: string }[]) => {
      if (!resend || !to.length) return false;
      const r = await call("send the email", "https://api.resend.com/emails", {
        method: "POST", headers: { Authorization: `Bearer ${resend}`, "Content-Type": "application/json" },
        body: JSON.stringify({ from, to, reply_to: replyTo, subject, html, ...(attachments ? { attachments } : {}) }),
      });
      if (!r.ok) console.log("resend said: " + (await r.text().catch(() => "")).slice(0, 300));
      return r.ok;
    };
    const page = (title: string, inner: string) =>
      `<div style="font-family:Inter,Segoe UI,Arial,sans-serif;max-width:560px;margin:0 auto;color:#17171A">` +
      `<div style="padding:18px 0 10px;border-bottom:3px solid #C80000"><span style="font-size:22px;font-weight:800;letter-spacing:.08em;color:#C80000">GRINYER</span>` +
      `<span style="display:block;font-size:12px;color:#6E6E76">Interior Doors &amp; Closets</span></div>` +
      `<h1 style="font-size:22px;margin:22px 0 10px">${esc(title)}</h1>${inner}` +
      `<p style="font-size:12px;color:#6E6E76;margin-top:28px;border-top:1px solid #E2E2E6;padding-top:12px">Grinyer Interior Doors &amp; Closets</p></div>`;

    // ---------------- closet drawing or invoice PDF: a ten minute link ----------------
    // Andrew 24 Dec: only people who can open that job may open its files
    // (install_file_ok, asked as the caller).
    if (action === "closet") {
      const path = String(body.path ?? "");
      const f = await one<{ path: string }>("the file", `install_closet_files?path=eq.${encodeURIComponent(path)}&select=path`);
      if (!f) return json({ error: "That file is not here" }, 404);
      const ok = await call("may they open it", `${url}/rest/v1/rpc/install_file_ok`, {
        method: "POST", headers: { ...asCaller, "Content-Type": "application/json" }, body: JSON.stringify({ p_path: f.path }) });
      if (!ok.ok || (await ok.json().catch(() => false)) !== true) return json({ error: "This file is not on one of your jobs" }, 403);
      const sg = await call("closet link", `${url}/storage/v1/object/sign/install-closets/${f.path}`, {
        method: "POST", headers: sj, body: JSON.stringify({ expiresIn: 600 }) });
      const signed = sg.ok ? (await sg.json().catch(() => ({})))?.signedURL : "";
      if (!signed) return json({ error: "The link could not be made" }, 500);
      return json({ url: `${url}/storage/v1${String(signed).startsWith("/") ? "" : "/"}${signed}` });
    }

    // ---------------- the job's QuickBooks invoice: a ten minute link ----------------
    // Andrew 24 Dec: "a button to pull up the invoice for reviewing and
    // collecting final payment". The QuickBooks thread keeps order_invoices +
    // bucket order-invoices; install_invoice_path (asked as the caller) gives
    // the path only to someone who may open that job.
    if (action === "invoice") {
      const p = await call("may they open it", `${url}/rest/v1/rpc/install_invoice_path`, {
        method: "POST", headers: { ...asCaller, "Content-Type": "application/json" }, body: JSON.stringify({ p_qbo: String(body.qbo_id ?? "") }) });
      const path = p.ok ? await p.json().catch(() => null) : null;
      if (!path || typeof path !== "string") return json({ error: "No Invoice Yet, or it is not on one of your jobs" }, 404);
      const sg = await call("invoice link", `${url}/storage/v1/object/sign/${INVOICE_BUCKET}/${path.split("/").map(encodeURIComponent).join("/")}`, {
        method: "POST", headers: sj, body: JSON.stringify({ expiresIn: 600 }) });
      const signed = sg.ok ? (await sg.json().catch(() => ({})))?.signedURL : "";
      if (!signed) return json({ error: "The invoice link could not be made" }, 500);
      return json({ url: `${url}/storage/v1${String(signed).startsWith("/") ? "" : "/"}${signed}` });
    }

    // ---------------- the customer's sign off email ----------------
    // Andrew 22 to 24 Dec: after the sign off the customer gets a thank you
    // with the paid invoice, the warranty, the referral program and How Did
    // We Do. Warranty wording and referral amounts are not settled yet, so
    // the email shows clear boxes for them. It goes to customers only when
    // CUSTOMER_EMAILS is on AND the job is paid in full; signoff_test sends
    // it to the caller's own address only (admins and Install Managers).
    const invoiceOf = async (order: number | null) => {
      if (!order) return undefined;
      return await one<{ qbo_number: string; total: number; balance: number; storage_path: string; file_name: string }>("the invoice",
        `order_invoices?access_order_id=eq.${order}&storage_path=not.is.null&order=saved_at.desc.nullslast&limit=1&select=qbo_number,total,balance,storage_path,file_name`);
    };
    const pdfOf = async (path: string) => {
      const r = await call("the invoice PDF", `${url}/storage/v1/object/${INVOICE_BUCKET}/${path.split("/").map(encodeURIComponent).join("/")}`, { headers: asService });
      if (!r.ok) return "";
      const b = new Uint8Array(await r.arrayBuffer()); let bin = "";
      for (let i = 0; i < b.length; i += 0x8000) bin += String.fromCharCode(...b.subarray(i, i + 0x8000));
      return btoa(bin);
    };
    // Andrew 24 Dec: "And a copy of the initial sales contract they signed":
    // the exact PDF the Quotation Utility stored at signing (bucket
    // signed-contracts, in-person/<job>/ or remote/<job>/), newest first, for
    // the Quotation Utility job linked to this Access order number.
    const contractOf = async (orderNo: string | null) => {
      if (!orderNo) return undefined;
      const jb = await one<{ id: string }>("the quote job", `jobs?access_order_no=eq.${encodeURIComponent(orderNo)}&order=updated.desc.nullslast&limit=1&select=id`).catch(() => undefined);
      if (!jb?.id) return undefined;
      let best: { path: string; at: string } | undefined;
      for (const pre of [`in-person/${encodeURIComponent(jb.id)}/`, `remote/${jb.id}/`]) {
        const r = await call("signed contracts", `${url}/storage/v1/object/list/${CONTRACT_BUCKET}`, { method: "POST", headers: sj,
          body: JSON.stringify({ prefix: pre, limit: 50, sortBy: { column: "created_at", order: "desc" } }) }).catch(() => null);
        const list = (r && r.ok ? await r.json().catch(() => []) : []) as { name: string; created_at: string }[];
        for (const f of list) if (/\.pdf$/i.test(f.name) && (!best || f.created_at > best.at)) best = { path: pre + f.name, at: f.created_at };
      }
      if (!best) return undefined;
      const d = await call("the signed contract", `${url}/storage/v1/object/${CONTRACT_BUCKET}/${best.path}`, { headers: asService }).catch(() => null);
      if (!d || !d.ok) return undefined;
      const b = new Uint8Array(await d.arrayBuffer()); let bin = "";
      for (let i = 0; i < b.length; i += 0x8000) bin += String.fromCharCode(...b.subarray(i, i + 0x8000));
      return { filename: "Signed Contract " + (best.path.split("/").pop() ?? "").replace(/^\d{4}-\d\d-\d\d-\d\d-\d\d-\d\d-/, ""), content: btoa(bin) };
    };
    const money = (n: unknown) => Number.isFinite(Number(n)) ? "$" + Number(n).toLocaleString("en-CA", { minimumFractionDigits: 2, maximumFractionDigits: 2 }) : "";
    const box = (title: string, inner: string) =>
      `<div style="border:1px solid #E2E2E6;border-radius:10px;padding:14px 16px;margin:14px 0"><div style="font-weight:800;font-size:15px;margin-bottom:6px">${esc(title)}</div>${inner}</div>`;
    const todo = (what: string) => `<div style="background:#FFF7D6;border:1px dashed #C9A400;border-radius:8px;padding:10px;font-size:13px;color:#6B5500">${esc(what)}</div>`;
    const signoffEmail = async (jj: Job, signedName: string, signedAt: string) => {
      const inv = await invoiceOf(jj.access_order_id);
      const pdf = inv ? await pdfOf(inv.storage_path) : "";
      const contract = await contractOf(jj.order_no);
      const first = clean(jj.first_name, 40) || "there";
      const when = new Date(signedAt).toLocaleDateString("en-CA", { timeZone: "America/Toronto", weekday: "long", month: "long", day: "numeric", year: "numeric" });
      const html = page("Thank You For Choosing Grinyer",
        `<p style="font-size:15px;line-height:1.5">Hi ${esc(first)},</p>` +
        `<p style="font-size:15px;line-height:1.5">Thank you for having us. Your installation${jj.order_no ? ` for Order ${esc(jj.order_no)}` : ""} was completed and signed off by ${esc(signedName)} on ${esc(when)}.</p>` +
        box("Your Paid Invoice", pdf && inv ? `<p style="font-size:14px;margin:0">Invoice ${esc(inv.qbo_number)} is attached. Total ${esc(money(inv.total))}, Balance ${esc(money(inv.balance))}.</p>`
                                           : todo("No invoice was found for this order, so none is attached.")) +
        box("Your Signed Contract", contract ? `<p style="font-size:14px;margin:0">A copy of the contract you signed is attached.</p>`
                                             : todo("No signed contract was found for this order, so none is attached.")) +
        box("Caring For Your Doors", `<p style="font-size:14px;margin:0">Our Door Care Guide is attached: what to avoid, quiet hinges, and why sliding doors can change with the seasons. Call us any time for an adjustment.</p>`) +
        box("Your Warranty", todo("Warranty wording to come from Andrew. Nothing is promised here until it is written.")) +
        box("How Did We Do?", `<p style="font-size:14px;margin:0 0 8px">Tell us how the install went. Every answer comes straight to our office.</p>` +
            todo("The How Did We Do page is not built yet. Its button goes here.")) +
        box("Refer A Friend", todo("Referral program and amounts to come from Andrew.")) +
        `<p style="font-size:13px;color:#6E6E76;line-height:1.5">Questions? Reply to this email or call the office.</p>`);
      const list: { filename: string; content: string }[] = [];
      if (pdf && inv) list.push({ filename: (inv.file_name || `Invoice ${inv.qbo_number}.pdf`).replace(/[\\/:*?"<>|]/g, " "), content: pdf });
      if (contract) list.push(contract);
      list.push({ filename: CARE_GUIDE_NAME, content: CARE_GUIDE_PDF });
      return { subject: "Thank You From Grinyer Interior Doors & Closets", html, files: list.length ? list : undefined, inv, contract: !!contract };
    };

    if (action === "signoff_test") {
      const mgr = await call("are they a manager", `${url}/rest/v1/rpc/can_manage_installs`, { method: "POST", headers: { ...asCaller, "Content-Type": "application/json" }, body: "{}" });
      if (!mgr.ok || (await mgr.json().catch(() => false)) !== true) return json({ error: "Only admins and Install Managers can send a test" }, 403);
      const jj = await jobOf(body.appt);
      if (!jj) return json({ error: "No such job" }, 404);
      if (!EMAIL.test(myEmail)) return json({ error: "Your login has no email address" }, 400);
      const e = await signoffEmail(jj, clean(body.name, 80) || [jj.first_name, jj.last_name].filter(Boolean).join(" ") || "the customer", new Date().toISOString());
      const sent = await mail([myEmail], "TEST: " + e.subject, `<div style="background:#E8F0FF;padding:8px 12px;font:13px Arial">Test copy for ${esc(myEmail)} only. The customer (${esc(jj.email ? jj.email.replace(/^(.).*(@.*)$/, "$1***$2") : "no email on file")}) was not sent anything.</div>` + e.html, e.files);
      return json({ ok: sent, to: myEmail, invoice: !!e.inv, contract: e.contract });
    }

    // ---------------- positions ----------------
    if (action === "positions") {
      const tr = await rest("trucks", "install_trucks?select=*&order=sort");
      let trucks = (tr.ok ? await tr.json().catch(() => []) : []) as Truck[];
      const key = Deno.env.get("TITAN_ACCESS_KEY") ?? "", tok = Deno.env.get("TITAN_TOKEN") ?? "", api = Deno.env.get("TITAN_API_URL") || "https://secure.certifiedtrackingsolutions.ca/api/v2/current-locations";
      if (!key || !tok) return json({ ok: true, trucks, titan: "no_key" });
      const newest = Math.max(0, ...trucks.map((t) => t.polled_at ? Date.parse(t.polled_at) : 0));
      if (Date.now() - newest > 55000) {
        // claim the poll first, so phones looking at the same moment make one call
        await rest("claim the poll", `install_trucks?polled_at=lt.${encodeURIComponent(new Date(Date.now() - 55000).toISOString())}`,
          { method: "PATCH", body: JSON.stringify({ polled_at: new Date().toISOString() }), headers: { Prefer: "return=minimal" } });
        try {
          const r = await call("titan current locations", api, { headers: {
            Accept: "application/json", Authorization: `Access-Key ${key}`, Token: tok } });
          if (r.ok) {
            const got = readTitan(await r.json().catch(() => null));
            for (const t of trucks) {
              const unit = (t.titan_unit ?? t.truck).toLowerCase();
              const hit = got.find((g) => g.unit.trim().toLowerCase() === unit.trim()) ?? got.find((g) => g.unit.toLowerCase().includes(unit.trim()));
              if (!hit) continue;
              await rest(`position ${t.truck}`, `install_trucks?truck=eq.${encodeURIComponent(t.truck)}`, { method: "PATCH",
                body: JSON.stringify({ lat: hit.lat, lng: hit.lng, speed_kmh: hit.speed, heading: hit.heading,
                  located_at: hit.at ?? new Date().toISOString(), sample: false,
                  ...(hit.odo != null ? { odometer_km: hit.odo, odometer_at: hit.at ?? new Date().toISOString() } : {}) }) });
            }
            const again = await rest("trucks again", "install_trucks?select=*&order=sort");
            if (again.ok) trucks = await again.json();
          } else console.log("titan said: " + (await r.text().catch(() => "")).slice(0, 300));
        } catch (e) { console.log("titan: " + ((e as Error)?.message ?? e)); }
      }
      return json({ ok: true, trucks, titan: "on" });
    }

    // ---------------- eta ----------------
    if (action === "eta") {
      const legs = Array.isArray(body.legs) ? (body.legs as Record<string, unknown>[]).slice(0, 12) : [];
      const gkey = Deno.env.get("GOOGLE_MAPS_KEY") ?? "";
      const shop = Deno.env.get("SHOP_ADDRESS") ?? "1177 Franklin Blvd, Cambridge, ON";
      if (!gkey) return json({ ok: true, map: "no_key", legs: legs.map(() => null) });
      const out: ({ seconds: number; meters: number; traffic: boolean } | null)[] = [];
      for (const l of legs) {
        const f = l.from === "shop" ? shop : clean(l.from, 240), t = l.to === "shop" ? shop : clean(l.to, 240);
        if (!f || !t) { out.push(null); continue; }
        // a departure in the past means "now"; future ones are predicted traffic
        let at = Date.parse(String(l.at ?? "")); if (!Number.isFinite(at) || at < Date.now() + 60000) at = 0;
        const slot = at ? Math.round(at / 900000) : Math.round(Date.now() / 600000);
        const ck = `${f.toLowerCase()}|${t.toLowerCase()}|${at ? "at" : "now"}${slot}`.slice(0, 600);
        const hit = await one<{ seconds: number; meters: number; traffic: boolean; computed_at: string }>("eta cache", `install_eta_cache?key=eq.${encodeURIComponent(ck)}&select=*`);
        if (hit && Date.now() - Date.parse(hit.computed_at) < 600000) { out.push(hit); continue; }
        const place = (s: string) => /^-?\d+(\.\d+)?,\s*-?\d+(\.\d+)?$/.test(s)
          ? { location: { latLng: { latitude: Number(s.split(",")[0]), longitude: Number(s.split(",")[1]) } } }
          : { address: s.includes("ON") || s.includes("Ontario") ? s : `${s}, Ontario, Canada` };
        const r = await call("google routes", "https://routes.googleapis.com/directions/v2:computeRoutes", {
          method: "POST", headers: { "Content-Type": "application/json", "X-Goog-Api-Key": gkey,
            "X-Goog-FieldMask": "routes.duration,routes.distanceMeters" },
          body: JSON.stringify({ origin: place(f), destination: place(t), travelMode: "DRIVE",
            routingPreference: "TRAFFIC_AWARE_OPTIMAL", ...(at ? { departureTime: new Date(at).toISOString(), trafficModel: "BEST_GUESS" } : {}) }),
        });
        const g = r.ok ? await r.json().catch(() => ({})) : {};
        if (!r.ok) console.log("google said: " + JSON.stringify(g).slice(0, 300));
        const route = g?.routes?.[0];
        if (!route?.duration) { out.push(null); continue; }
        const v = { seconds: parseInt(String(route.duration), 10), meters: Number(route.distanceMeters ?? 0), traffic: true };
        out.push(v);
        await rest("save eta", "install_eta_cache?on_conflict=key", { method: "POST",
          headers: { Prefer: "resolution=merge-duplicates" }, body: JSON.stringify({ key: ck, ...v, computed_at: new Date().toISOString() }) });
      }
      return json({ ok: true, map: "google", legs: out });
    }

    // everything below is about one job
    // ---------------- truck change (Andrew 23 Dec) ----------------
    // A truck change never touches Access: the jobs stay as booked, the app
    // follows the truck they really drive (GPS, inspection), and Sanchita
    // is told by email. Her address comes from her sign in on the People
    // screen (profile name starting "Sanchita"), else TRUCK_CHANGE_TO,
    // else the office.
    if (action === "truck_change") {
      const day = clean(body.day, 10), to = clean(body.to, 20), was = clean(body.from, 20), cal = clean(body.calendar, 60);
      if (!TRUCKS.includes(to)) return json({ error: "Which truck?" }, 400);
      let who: string[] = (Deno.env.get("TRUCK_CHANGE_TO") ?? "").split(",").map((x) => x.trim()).filter((x) => EMAIL.test(x));
      if (!who.length) {
        const sp = await rest("sanchita", `profiles?select=id&name=ilike.sanchita*&limit=1`);
        const sid = sp.ok ? ((await sp.json().catch(() => [])) as { id: string }[])[0]?.id : undefined;
        if (sid) {
          const au = await call("her email", `${url}/auth/v1/admin/users/${sid}`, { headers: asService });
          const em = au.ok ? String((await au.json().catch(() => ({})))?.email ?? "") : "";
          if (EMAIL.test(em)) who = [em];
        }
      }
      if (!who.length) who = office;
      const title = `${myName} Switched To The ${to}`;
      const sent = await mail(who, `Truck Change: ${myName} Is In The ${to} Today`, page(title,
        `<p style="font-size:15px;line-height:1.5"><b>${esc(myName)}</b> is driving the <b>${esc(to)}</b> on ${esc(day)}` +
        (was ? `, switched from the <b>${esc(was)}</b>` : "") + `.</p>` +
        (cal ? `<p style="font-size:15px;line-height:1.5">Their installs stay booked in the ${esc(cal)} calendar. Nothing was changed in Access.</p>` : "") +
        `<p style="font-size:15px;line-height:1.5">Tracking, Leave By times and the office map now use the ${esc(to)}\u2019s GPS.</p>`));
      await rest("log the event", "install_events", { method: "POST", body: JSON.stringify({
        appt_id: null, day: /^\d{4}-\d\d-\d\d$/.test(day) ? day : new Date().toISOString().slice(0, 10), truck: to,
        kind: "truck_change", detail: { from: was || null, calendar: cal || null }, who: user.id, who_name: myName,
        emailed_at: sent ? new Date().toISOString() : null }) });
      return json({ ok: true, emailed: sent });
    }

    // ---------------- invited to nothing (coordinator + Andrew 23 Dec) ----------------
    // The app never falls back to a truck's calendar. A sign in that is on
    // no invite list today sees "call the office", and the office is told
    // so the name gets fixed in Access or on the People screen.
    if (action === "no_jobs") {
      const day = clean(body.day, 10);
      const sent = await mail(office, `Installer App: No Installs Found For ${myName}`, page(`No Installs Found For ${myName}`,
        `<p style="font-size:15px;line-height:1.5"><b>${esc(myName)}</b> opened the installer app on ${esc(day)} and is not on the invite list of any install that day.</p>` +
        `<p style="font-size:15px;line-height:1.5">Check the appointment invites in Access. The app matches the whole name from the People screen, or the first name when nobody else shares it.</p>`));
      await rest("log the event", "install_events", { method: "POST", body: JSON.stringify({
        appt_id: null, day: /^\d{4}-\d\d-\d\d$/.test(day) ? day : new Date().toISOString().slice(0, 10), truck: clean(body.truck, 20) || null,
        kind: "no_jobs", detail: {}, who: user.id, who_name: myName, emailed_at: sent ? new Date().toISOString() : null }) });
      return json({ ok: true, emailed: sent });
    }

    let j = await jobOf(body.appt);
    if (!j && action !== "problem") return json({ error: "That job is not on the schedule" }, 404);
    // Security review 25 Dec 2026: an installer acts only on jobs they are
    // invited to (the same jobs their app shows). Office logins (admin, user)
    // and Install Managers keep every job.
    if (j && prof.role === "installer") {
      const ok = await call("is it their job", `${url}/rest/v1/rpc/install_appt_ok`, {
        method: "POST", headers: { ...asCaller, "Content-Type": "application/json" }, body: JSON.stringify({ p_appt: j.appt_id }) });
      if (!ok.ok || (await ok.json().catch(() => false)) !== true) return json({ error: "That job is not one of yours" }, 403);
    }
    // the truck they are really driving today, not the calendar it is booked in
    if (j) {
      const d = await one<{ truck: string }>("their truck", `install_days?day=eq.${j.day}&installer=eq.${encodeURIComponent(user.id)}&select=truck`);
      if (d?.truck) j = { ...j, truck: d.truck };
    }

    // ---------------- on the way ----------------
    if (action === "on_way" && j) {
      const had = await one<{ id: number }>("already sent", `install_events?appt_id=eq.${j.appt_id}&kind=eq.on_way&select=id`);
      if (had) return json({ ok: true, already: true });
      const token = Array.from(crypto.getRandomValues(new Uint8Array(18)), (b) => b.toString(16).padStart(2, "0")).join("");
      const exp = new Date(Date.now() + TRACK_HOURS * 3600000).toISOString();
      const to = j.email && EMAIL.test(j.email) ? j.email : "";
      // Andrew 23 Dec: no customer emails or tracking while the app is tested.
      // Only CUSTOMER_EMAILS=on (a Supabase secret, set when Andrew says so) sends.
      const customerEmails = (Deno.env.get("CUSTOMER_EMAILS") ?? "").trim().toLowerCase() === "on";
      if (customerEmails) await rest("make the tracking link", "install_tracking", { method: "POST",
        body: JSON.stringify({ token, appt_id: j.appt_id, truck: j.truck, expires_at: exp, emailed_to: to || null }) });
      const link = `${Deno.env.get("TRACK_PAGE_URL") ?? "https://dealers.gidc.ca/track.html"}?t=${token}`;
      const eta = clean(body.eta, 20);   // "10:42 AM", worked out by the app
      let sent = false;
      if (to && customerEmails) {
        const first = clean(j.first_name, 40) || "there";
        sent = await mail([to], "Your Grinyer Installers Are On Their Way", page("Your Installers Are On Their Way",
          `<p style="font-size:15px;line-height:1.5">Hi ${esc(first)},</p>` +
          `<p style="font-size:15px;line-height:1.5">Our installation team has left and is heading to you now${eta ? `. We expect to arrive at about <b>${esc(eta)}</b>` : ""}.</p>` +
          `<p style="margin:22px 0"><a href="${esc(link)}" style="background:#C80000;color:#fff;text-decoration:none;font-weight:700;padding:13px 22px;border-radius:10px;display:inline-block">Track Your Installers Live</a></p>` +
          `<p style="font-size:13px;color:#6E6E76;line-height:1.5">The map shows the truck until it arrives, then the link stops working. Questions? Reply to this email or call the office.</p>`));
      }
      await logEvent(j, "on_way", { emailed_to: sent && to ? to.replace(/^(.).*(@.*)$/, "$1***$2") : null, held: !!to && !customerEmails, eta, link_expires: exp }, sent);
      return json({ ok: true, emailed: sent, no_email: !to, held: !!to && !customerEmails });
    }

    // ---------------- running late ----------------
    if (action === "late" && j) {
      const mins = Math.max(0, Math.min(600, Math.round(Number(body.minutes) || 0)));
      const note = clean(body.note, 400);
      const sent = await mail(office, `Running Late: ${j.truck} About ${mins} Min Behind For ${clean(j.client, 60)}`, page(`${j.truck} Is Running About ${mins} Minutes Late`,
        `<p style="font-size:15px">Next job: <b>${esc(j.client)}</b>, ${esc(j.address)}, booked ${esc(j.starts_at.slice(11, 16))}.</p>` +
        (j.phone ? `<p style="font-size:15px">Customer phone: <a href="tel:${esc(j.phone)}">${esc(j.phone)}</a></p>` : "") +
        (note ? `<p style="font-size:15px">Installer note: ${esc(note)}</p>` : "") +
        `<p style="font-size:13px;color:#6E6E76">Sent by ${esc(myName)} from the installer app${body.auto ? " (nobody answered the prompt, so it was sent anyway)" : ""}. Mark the customer told on the Installs Today screen.</p>`));
      await logEvent(j, "late", { minutes: mins, note, auto: !!body.auto }, sent);
      return json({ ok: true, emailed: sent });
    }

    // ---------------- checklist problem / leaving short ----------------
    if (action === "problem") {
      const day = clean(body.day, 10), truck = clean(body.truck, 20);
      const items = (Array.isArray(body.items) ? body.items : []).map((x) => clean(x, 120)).filter(Boolean).slice(0, 30);
      const note = clean(body.note, 400), short = body.short === true;
      if (!items.length && !note) return json({ error: "What is the problem?" }, 400);
      const img = String(body.image ?? "").replace(/^data:image\/\w+;base64,/, "").replace(/\s+/g, "");
      const att = img && /^[A-Za-z0-9+/]+=*$/.test(img) && img.length * 0.75 < MAX_PHOTO_BYTES ? [{ filename: "problem.jpg", content: img }] : undefined;
      const title = short ? `${truck} Is Leaving Short` : `${truck} Start Checklist Problem`;
      const sent = await mail(office, title, page(title,
        `<ul style="font-size:15px">${items.map((i) => `<li>${esc(i)}</li>`).join("")}</ul>` +
        (note ? `<p style="font-size:15px">Note: ${esc(note)}</p>` : "") +
        `<p style="font-size:13px;color:#6E6E76">From ${esc(myName)}, ${esc(day)}.</p>`), att);
      await rest("log the event", "install_events", { method: "POST", body: JSON.stringify({
        appt_id: j?.appt_id ?? null, day: /^\d{4}-\d\d-\d\d$/.test(day) ? day : new Date().toISOString().slice(0, 10), truck,
        kind: short ? "leaving_short" : "checklist_problem", detail: { items, note, photo: !!att },
        who: user.id, who_name: myName, emailed_at: sent ? new Date().toISOString() : null }) });
      return json({ ok: true, emailed: sent });
    }

    // ---------------- door photo to CompanyCam ----------------
    if (action === "photo" && j) {
      const token = Deno.env.get("COMPANYCAM_TOKEN") ?? "";
      if (!token) return json({ error: "CompanyCam is not set up (COMPANYCAM_TOKEN)" }, 400);
      const door = clean(body.door, 12), side = String(body.side ?? "");
      // Andrew 24 Dec: arrival checklist photos of existing damage, side "damage", door D1, D2...
      const damage = side === "damage";
      if (damage ? !/^D\d{1,3}$/.test(door) : !/^\d+[A-Za-z]?$/.test(door)) return json({ error: "Which door?" }, 400);
      if (side !== "outside" && side !== "inside" && !damage) return json({ error: "Outside or inside?" }, 400);
      const where = clean(body.location, side === "damage" ? 120 : 60);
      const img = String(body.image ?? "").replace(/^data:image\/\w+;base64,/, "").replace(/\s+/g, "");
      if (!img || !/^[A-Za-z0-9+/]+=*$/.test(img)) return json({ error: "The photo did not come through" }, 400);
      if (img.length * 0.75 > MAX_PHOTO_BYTES) return json({ error: "The photo is too large" }, 413);
      const bytes = Uint8Array.from(atob(img), (c) => c.charCodeAt(0));
      if (bytes[0] !== 0xff || bytes[1] !== 0xd8) return json({ error: "That is not a JPEG photo" }, 400);
      const ccHead = (who?: string) => ({ Authorization: `Bearer ${token}`, Accept: "application/json", "Content-Type": "application/json", ...(who ? { "X-CompanyCam-User": who } : {}) });

      // the project: the measurement job's own (Quotation Utility), else ours for this Access order, else a new one
      let link: { project_id: string; project_url?: string } | undefined;
      if (j.order_no) {
        const mj = await one<{ id: string }>("measurement job", `jobs?select=id&access_order_no=eq.${encodeURIComponent(j.order_no)}&limit=1`);
        if (mj) link = await one("its project", `companycam_projects?select=project_id,project_url&job_id=eq.${encodeURIComponent(mj.id)}`);
      }
      const ourKey = `access-order-${j.access_order_id ?? `appt-${j.appt_id}`}`;
      if (!link) link = await one("our project", `companycam_projects?select=project_id,project_url&job_id=eq.${encodeURIComponent(ourKey)}`);
      if (!link) {
        const name = [clean(j.first_name, 40), clean(j.last_name, 60)].filter(Boolean).join(" ") || clean(j.client, 100) || `Order ${j.order_no}`;
        const project: Record<string, unknown> = { name };
        if (j.address) project.address = { street_address_1: clean(j.address.split(",")[0], 120), city: clean(j.city, 60), state: "ON", country: "CA" };
        const contact: Record<string, string> = { name };
        if (j.email && EMAIL.test(j.email)) contact.email = j.email;
        if (j.phone) contact.phone_number = clean(j.phone, 40);
        project.primary_contact = contact;
        const c = await call("create project", `${CC}/projects`, { method: "POST", headers: ccHead(), body: JSON.stringify({ project }) });
        if (!c.ok) return json({ error: `CompanyCam would not make the project (${c.status})`, retry: c.status >= 500 }, 502);
        const made = await c.json().catch(() => ({}));
        if (!made?.id) return json({ error: "CompanyCam made no project", retry: true }, 502);
        link = { project_id: String(made.id), project_url: String(made.project_url ?? "") };
        await rest("save our link", "companycam_projects?on_conflict=job_id", { method: "POST",
          headers: { Prefer: "resolution=ignore-duplicates" },
          body: JSON.stringify({ job_id: ourKey, project_id: link.project_id, project_url: link.project_url, how: "created by the installer app", made_by: user.id }) });
      }
      const path = `${new Date().toISOString().slice(0, 10)}/install-${j.appt_id}-${door}-${side}-${crypto.randomUUID()}.jpg`;
      const up = await call("store the photo", `${url}/storage/v1/object/${CC_BUCKET}/${path}`, {
        method: "POST", headers: { ...asService, "Content-Type": "image/jpeg", "x-upsert": "false" }, body: bytes });
      if (!up.ok) return json({ error: "The photo could not be stored", retry: true }, 500);
      const sg = await call("link for companycam", `${url}/storage/v1/object/sign/${CC_BUCKET}/${path}`, {
        method: "POST", headers: sj, body: JSON.stringify({ expiresIn: 86400 }) });
      const signed = sg.ok ? (await sg.json().catch(() => ({})))?.signedURL : "";
      if (!signed) return json({ error: "The photo link could not be made", retry: true }, 500);
      const uri = `${url}/storage/v1${String(signed).startsWith("/") ? "" : "/"}${signed}`;
      const label = damage ? `Existing Damage Before Work, Photo ${door.slice(1)}${where ? ": " + where : ""}`
        : `Door ${door}${where ? " " + where : ""}, ${side === "outside" ? "Outside" : "Inside"}, Install Complete`;
      const lat = Number(body.lat), lon = Number(body.lon);
      const coordinates = Number.isFinite(lat) && Number.isFinite(lon) && (lat || lon) ? { lat, lon } : undefined;
      const post = (who?: string, d = label) => call("add the photo", `${CC}/projects/${encodeURIComponent(link!.project_id)}/photos`, {
        method: "POST", headers: ccHead(who), body: JSON.stringify({ photo: { uri, captured_at: Math.floor(Date.now() / 1000),
          description: d, tags: damage ? ["Install", "Existing Damage"] : ["Install", `Door ${door}`, side === "outside" ? "Outside" : "Inside"], ...(coordinates ? { coordinates } : {}) } }) });
      let p = await post(EMAIL.test(myEmail) ? myEmail : undefined);
      if (!p.ok && p.status >= 400 && p.status < 500 && p.status !== 401 && p.status !== 404) p = await post(undefined, `${label} (taken by ${myName})`);
      if (!p.ok) return json({ error: `CompanyCam would not take the photo (${p.status})`, retry: p.status >= 500 || p.status === 429 }, 502);
      const photo = await p.json().catch(() => ({}));
      await rest("save the photo", "install_photos?on_conflict=appt_id,door_no,side", { method: "POST",
        headers: { Prefer: "resolution=merge-duplicates" },
        body: JSON.stringify({ appt_id: j.appt_id, door_no: door, side, cc_photo_id: String(photo?.id ?? ""), cc_project: link.project_id, who: user.id, at: new Date().toISOString() }) });
      return json({ ok: true, project: link.project_url ?? link.project_id });
    }

    // ---------------- sign off ----------------
    if (action === "signoff" && j) {
      const name = clean(body.name, 80);
      if (name.length < 2) return json({ error: "The customer's name, please" }, 400);
      const sig = String(body.signature ?? "").replace(/^data:image\/png;base64,/, "").replace(/\s+/g, "");
      if (!sig || !/^[A-Za-z0-9+/]+=*$/.test(sig) || sig.length * 0.75 > 2 * 1024 * 1024) return json({ error: "The signature did not come through" }, 400);
      const png = Uint8Array.from(atob(sig), (c) => c.charCodeAt(0));
      if (png[0] !== 0x89 || png[1] !== 0x50) return json({ error: "The signature did not come through" }, 400);
      const path = `${j.day}/${j.appt_id}-${Date.now()}.png`;
      const up = await call("store the signature", `${url}/storage/v1/object/${SIGN_BUCKET}/${path}`, {
        method: "POST", headers: { ...asService, "Content-Type": "image/png", "x-upsert": "false" }, body: png });
      if (!up.ok) return json({ error: "The signature could not be saved. Run installer.sql.", retry: true }, 500);
      // Andrew 24 Dec: E Transfer needs proof it was sent (a photo or screenshot)
      let proofPath: string | null = null, proofB64 = "";
      if (String(body.payment_method ?? "") === "etransfer") {
        const pm = /^data:image\/(jpeg|png|webp);base64,([A-Za-z0-9+/]+=*)$/.exec(String(body.proof ?? "").replace(/\s+/g, ""));
        if (!pm || pm[2].length * 0.75 > 8 * 1024 * 1024) return json({ error: "Add the proof that the E Transfer was sent" }, 400);
        proofB64 = pm[2];
        proofPath = `${j.day}/${j.appt_id}-etransfer-${Date.now()}.${pm[1] === "jpeg" ? "jpg" : pm[1]}`;
        const pu = await call("store the E Transfer proof", `${url}/storage/v1/object/${SIGN_BUCKET}/${proofPath}`, {
          method: "POST", headers: { ...asService, "Content-Type": "image/" + pm[1], "x-upsert": "false" }, body: Uint8Array.from(atob(proofB64), (c) => c.charCodeAt(0)) });
        if (!pu.ok) return json({ error: "The E Transfer proof could not be saved", retry: true }, 500);
      }
      const amount = Number(body.amount);
      const row = {
        appt_id: j.appt_id, signed_name: name, ticks: typeof body.ticks === "object" && body.ticks ? body.ticks : {},
        needs_attention: clean(body.needs_attention, 600) || null, signature_path: path,
        payment_method: clean(body.payment_method, 30) || null,
        amount_collected: Number.isFinite(amount) && amount >= 0 && amount < 1000000 ? Math.round(amount * 100) / 100 : null,
        paid_in_full: body.paid_in_full === true, photos_ok: body.photos === true, payment_proof_path: proofPath, signed_at: new Date().toISOString(), who: user.id, who_name: myName,
      };
      const s = await rest("save the sign off", "install_signoffs?on_conflict=appt_id", { method: "POST",
        headers: { Prefer: "resolution=merge-duplicates" }, body: JSON.stringify(row) });
      if (!s.ok) return json({ error: "The sign off could not be saved", retry: true }, 500);
      // Phase 1 jambs (Andrew 24 Dec): a short sign off, no payment, no thank you email
      if (j.phase === "jambs") {
        await mail(office, `Phase 1 Jambs Signed Off: ${clean(j.client, 60)}${j.order_no ? " · Order " + j.order_no : ""}`,
          page("Phase 1 Jambs Signed Off", `<p style="font-size:15px;line-height:1.6"><b>${esc(j.client)}</b>${j.order_no ? ` · Order ${esc(j.order_no)}` : ""}<br>` +
            `Signed by ${esc(name)} · installer ${esc(myName)}` +
            (row.needs_attention ? `<br><br><b style="color:#C80000">Needs Attention:</b> ${esc(row.needs_attention)}` : "") +
            `</p><p style="font-size:13px;color:#6E6E76">Book Phase 2, the doors.</p>`)).catch(() => false);
        await logEvent(j, "done", { phase: "jambs", needs_attention: !!row.needs_attention }, false);
        await rest("end tracking", `install_tracking?appt_id=eq.${j.appt_id}&ended_at=is.null`, { method: "PATCH", body: JSON.stringify({ ended_at: new Date().toISOString() }) });
        return json({ ok: true, phase: "jambs" });
      }
      // the office hears about every sign off and the payment (office emails stay on)
      const inv = await invoiceOf(j.access_order_id).catch(() => undefined);
      const pm: Record<string, string> = { visa: "Visa Machine", cheque: "Cheque", etransfer: "E Transfer", balance: "Balance Owing" };
      await mail(office, `Signed Off: ${clean(j.client, 60)}${j.order_no ? " · Order " + j.order_no : ""} · ${row.paid_in_full ? "Paid In Full" : "Balance Owing"}`,
        page("Job Signed Off", `<p style="font-size:15px;line-height:1.6"><b>${esc(j.client)}</b>${j.order_no ? ` · Order ${esc(j.order_no)}` : ""}<br>` +
          `Signed by ${esc(name)} · installer ${esc(myName)}<br>` +
          `Payment: <b>${esc(pm[row.payment_method ?? ""] ?? row.payment_method ?? "None recorded")}</b>${row.amount_collected != null ? ` · ${esc(money(row.amount_collected))} collected` : ""}<br>` +
          `Paid In Full: <b>${row.paid_in_full ? "Yes" : "No"}</b>` +
          (inv ? `<br>QuickBooks Invoice ${esc(inv.qbo_number)}: total ${esc(money(inv.total))}, balance before today ${esc(money(inv.balance))}` : "<br>No QuickBooks invoice found for this order") +
          (row.needs_attention ? `<br><br><b style="color:#C80000">Needs Attention:</b> ${esc(row.needs_attention)}` : "") +
          (proofPath ? "<br>E Transfer proof attached" : "") +
          `</p><p style="font-size:13px;color:#6E6E76">Nothing was written to QuickBooks. Record the payment there.</p>`),
        proofB64 ? [{ filename: "E Transfer Proof " + (j.order_no || j.appt_id) + "." + proofPath!.split(".").pop(), content: proofB64 }] : undefined).catch(() => false);
      // the customer's thank you: held until Andrew turns CUSTOMER_EMAILS on, and only when paid in full
      const customerEmails = (Deno.env.get("CUSTOMER_EMAILS") ?? "").trim().toLowerCase() === "on";
      const to = j.email && EMAIL.test(j.email) ? j.email : "";
      let thanked = false;
      if (customerEmails && to && row.paid_in_full) {
        const e = await signoffEmail(j, name, row.signed_at);
        thanked = await mail([to], e.subject, e.html, e.files);
      }
      await logEvent(j, "done", { paid_in_full: row.paid_in_full, needs_attention: !!row.needs_attention,
        thank_you: thanked ? "sent" : !to ? "no email" : !row.paid_in_full ? "waits for payment" : "held" }, thanked);
      await rest("end tracking", `install_tracking?appt_id=eq.${j.appt_id}&ended_at=is.null`, { method: "PATCH", body: JSON.stringify({ ended_at: new Date().toISOString() }) });
      return json({ ok: true, paid_in_full: row.paid_in_full });
    }

    return json({ error: "Unknown action" }, 400);
  } catch (e) {
    console.log("failed: " + ((e as Error)?.message ?? e));
    return json({ error: "Something went wrong just now", retry: true }, 502);
  }
});
