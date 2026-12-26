// Supabase Edge Function: paint-signoff   (Final Measure 1.31, 20 Dec 2026,
// sql/paint-signoff.sql, the homeowner page measurement.gidc.ca/paint)
//
// Andrew, 20 Dec 2026: when the homeowner cannot confirm the paint colour
// at the measurement, the paint sign off goes to them by email to choose
// and sign on their own phone or computer, with Sanchita copied to follow
// up. The page has a short note, a drop box with the four standard
// Sherwin Williams colours (with their codes) and Benjamin Moore Chantilly
// Lace, all in a semi gloss finish, says a late choice adds to the lead
// time and can delay the install, and that custom colours cost extra (ask
// the salesperson). Signed, it updates the order by itself (the dealer
// portal order, Final Measure, and Access through the server). A first
// choice is not a change order; the same form sent again later for a
// change is, and the change order group is emailed.
//
// One function, five actions, chosen by body.action:
//   send    staff (an administrator or a Measure Tech, signed in): emails
//           the link. Any earlier unsigned link for the order stops working.
//   status  staff: where the latest link for the order stands.
//   cancel  staff: stops an unsigned link working.
//   open    homeowner (link secret): what to choose, as sent.
//   sign    homeowner: the colours, the name and the signature. The server
//           records its own time and the homeowner's IP address and browser.
//
// Deploy: Supabase dashboard, Edge Functions, Deploy a new function, Via
// Editor, named exactly paint-signoff. Paste this in. Then in its Details
// turn OFF "Verify JWT": the homeowner has no login. The function checks
// the staff login itself.
//
// Needs sql/paint-signoff.sql run first. Secrets (Edge Functions, Secrets):
//   RESEND_API_KEY        already set for the order emails
//   PAINT_EMAIL_FROM      optional, falls back to CONTRACT_EMAIL_FROM, then ORDER_EMAIL_FROM
//   PAINT_SIGNOFF_CC      optional, who is copied (comma separated). Without
//                         it, the login named Sanchita is copied.
//   PAINT_PAGE_URL        optional, defaults to https://measurement.gidc.ca/paint
//
// The link secret is 32 random bytes, sent once in the email and never
// stored: the table keeps only its SHA-256. It rides after the # in the
// link, so it never reaches a server log.
//
// No imports, on purpose, like the other functions.

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const EMAIL = /^[^\s@,;<>]+@[^\s@,;<>]+\.[^\s@,;<>]+$/;
const MAX_SIG = 1_500_000;

/* the colours the homeowner may pick (names exactly as the Quotation
   Utility, the portal and Access know them) */
export const PAINTS = [
  { name: "Extra White",    code: "SW 7006", maker: "Sherwin Williams" },
  { name: "Pure White",     code: "SW 7005", maker: "Sherwin Williams" },
  { name: "Alabaster",      code: "SW 7008", maker: "Sherwin Williams" },
  { name: "Pearly White",   code: "SW 7009", maker: "Sherwin Williams" },
  { name: "Chantilly Lace", code: "OC-65",   maker: "Benjamin Moore" },
];
const paintOf = (n: unknown) => PAINTS.find((p) => p.name.toLowerCase() === String(n ?? "").trim().toLowerCase());
// a colour on the order that is a real choice the homeowner may keep (STD White means not chosen yet)
const keepable = (c: unknown) => { const s = String(c ?? "").trim(); return !!s && !paintOf(s) && !/^std white$/i.test(s) && !/^no colour/i.test(s); };

async function call(what: string, url: string, init: RequestInit, ms = 20000) {
  const started = Date.now();
  const stop = new AbortController();
  const timer = setTimeout(() => stop.abort(), ms);
  try {
    const r = await fetch(url, { ...init, signal: stop.signal });
    console.log(`${what}: ${r.status} in ${Date.now() - started}ms`);
    return r;
  } catch (e) {
    throw new Error(`${what} ${(e as Error)?.name === "AbortError" ? `gave up after ${ms}ms` : (e as Error)?.message}`);
  } finally {
    clearTimeout(timer);
  }
}

const esc = (v: unknown) =>
  String(v ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c] as string));
const day = (v: unknown) => {
  const d = new Date(String(v ?? ""));
  return isNaN(d.getTime()) ? "" : d.toLocaleDateString("en-CA", { timeZone: "America/Toronto", year: "numeric", month: "long", day: "numeric" });
};
const when = (v: unknown) => {
  const d = new Date(String(v ?? ""));
  return isNaN(d.getTime()) ? "" : d.toLocaleString("en-CA", {
    timeZone: "America/Toronto", year: "numeric", month: "long", day: "numeric", hour: "numeric", minute: "2-digit" }) + " Eastern";
};
const hex = (buf: ArrayBuffer) => [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, "0")).join("");
const sha256 = async (s: string) => hex(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s)));
const newSecret = () => {
  const b = crypto.getRandomValues(new Uint8Array(32));
  return btoa(String.fromCharCode(...b)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};
const ipOf = (req: Request) =>
  (req.headers.get("cf-connecting-ip") ?? (req.headers.get("x-forwarded-for") ?? "").split(",")[0] ??
   req.headers.get("x-real-ip") ?? "").trim() || "unknown";
const uniq = (a: string[]) => [...new Set(a.map((x) => String(x ?? "").trim().toLowerCase()))].filter((e) => EMAIL.test(e));
const tc = (s: string) => s.replace(/\b([a-z])/g, (m) => m.toUpperCase());     // Title Case, Andrew 9 Dec

type Group = { colour: string; doors: string[]; locations: string[] };
type Hw = { opening: string; location?: string; was?: string; now?: string; handleType?: string; handleStyle?: string; hwColour?: string };
type Row = {
  id: string; order_id: string; kind: "first" | "change"; job_id: string | null; customer: string | null; address: string | null;
  rep_name: string | null; colours: Group[]; hardware: Hw[]; sent_to: string; cc: string[]; sent_by: string | null;
  sent_by_name: string | null; sent_by_email: string | null; sent_at: string; expires_at: string; opened_at: string | null;
  status: string; signer_name: string | null; picks: { colour: string; doors: string[]; to: string }[] | null;
  signed_at: string | null; co_id: string | null; emails: { kind: string; at: string; to: string[]; cc: string[] }[];
};
const publicRow = (r: Row) => ({
  id: r.id, kind: r.kind, status: r.status, sentTo: r.sent_to, cc: r.cc, sentAt: r.sent_at, sentBy: r.sent_by_name,
  openedAt: r.opened_at, signedAt: r.signed_at, name: r.signer_name, picks: r.picks, expiresAt: r.expires_at, coId: r.co_id,
});

/* ---------- the emails, in the house look (logo, Grinyer red, Title Case) ---------- */
const INK = "#17171A", RED = "#C80000", MUTED = "#6E6E76", RULE = "#E2E2E6", PAPER = "#F6F6F7";
const LOGO = "https://measurement.gidc.ca/grinyer-logo.png";
const FONT = "-apple-system,Segoe UI,Roboto,Helvetica,Arial,sans-serif";
const P = (t: string, extra = "") => `<p style="font-size:15px;line-height:1.55;margin:0 0 14px;color:${INK};${extra}">${t}</p>`;
function shell(title: string, body: string) {
  return `<div style="background:${PAPER};padding:24px 12px;font-family:${FONT}">` +
    `<div style="max-width:600px;margin:0 auto;background:#fff;border:1px solid ${RULE};border-radius:10px;overflow:hidden">` +
    `<div style="padding:22px 28px 16px;border-bottom:4px solid ${RED};text-align:left">` +
    `<img src="${LOGO}" width="220" alt="Grinyer Interior Doors &amp; Closets" style="display:block;width:220px;max-width:100%;height:auto;border:0"></div>` +
    `<div style="padding:24px 28px 8px">` +
    `<h1 style="font-size:21px;line-height:1.3;margin:0 0 16px;color:${INK};font-weight:700">${esc(title)}</h1>` + body + `</div>` +
    `<div style="padding:14px 28px 20px;border-top:1px solid ${RULE};color:${MUTED};font-size:12px;line-height:1.5">` +
    `Grinyer Interior Doors &amp; Closets, 1177 Franklin Blvd, Cambridge, ON &nbsp;·&nbsp; 877 566 4052 &nbsp;·&nbsp; ` +
    `<a href="https://gidc.ca" style="color:${MUTED}">gidc.ca</a></div></div></div>`;
}
const button = (href: string, t: string) =>
  `<p style="margin:22px 0 24px"><a href="${esc(href)}" style="display:inline-block;background:${RED};color:#fff;text-decoration:none;` +
  `padding:13px 26px;border-radius:8px;font-weight:700;font-size:16px;font-family:${FONT}">${esc(t)}</a></p>`;
const paintTable = () =>
  `<table role="presentation" style="border-collapse:collapse;width:100%;margin:4px 0 16px;font-size:14px;color:${INK}">` +
  `<tr><th align="left" style="padding:7px 10px;border-bottom:2px solid ${RULE};font-size:12px;color:${MUTED};text-transform:uppercase;letter-spacing:.04em">Colour</th>` +
  `<th align="left" style="padding:7px 10px;border-bottom:2px solid ${RULE};font-size:12px;color:${MUTED};text-transform:uppercase;letter-spacing:.04em">Paint Code</th>` +
  `<th align="left" style="padding:7px 10px;border-bottom:2px solid ${RULE};font-size:12px;color:${MUTED};text-transform:uppercase;letter-spacing:.04em">Brand</th></tr>` +
  PAINTS.map((p) => `<tr><td style="padding:7px 10px;border-bottom:1px solid ${RULE}"><b>${esc(p.name)}</b></td>` +
    `<td style="padding:7px 10px;border-bottom:1px solid ${RULE}">${esc(p.code)}</td>` +
    `<td style="padding:7px 10px;border-bottom:1px solid ${RULE}">${esc(p.maker)}</td></tr>`).join("") + `</table>`;
const NOTE_LEAD = "Please choose soon: a delay in choosing your paint colour adds to your lead time and can delay your installation.";
const NOTE_FINISH = "Every colour is applied in our factory in a durable Semi Gloss finish.";
const NOTE_CUSTOM = (rep: string) => `Custom colours are available for an extra charge. Please contact ${rep} for more information.`;

export function sendEmail(r: { customer: string; rep: string; kind: string; link: string; expires: string }) {
  const change = r.kind === "change";
  const title = change ? "Confirm Your Door Paint Colour Change" : "Choose the Paint Colour for Your New Doors";
  const intro = change
    ? "You asked to change the paint colour of your doors. Please choose the new colour and sign to confirm it."
    : "Thank you for choosing Grinyer. To finish your order we need you to choose the paint colour for your new doors and sign to confirm it. It takes about a minute on a phone, tablet or computer.";
  const html = shell(title,
    P(`Hello ${esc(r.customer || "there")},`) + P(esc(intro)) +
    P(`Choose from our four standard <b>Sherwin Williams</b> colours, or <b>Chantilly Lace</b> from <b>Benjamin Moore</b>:`, "margin-bottom:6px") +
    paintTable() + P(esc(NOTE_FINISH)) +
    button(r.link, change ? "Choose and Sign" : "Choose Your Colour and Sign") +
    `<div style="background:#FFF4F4;border-left:4px solid ${RED};padding:12px 14px;margin:0 0 16px;font-size:14px;line-height:1.5;color:${INK}"><b>${esc(NOTE_LEAD)}</b></div>` +
    P(esc(NOTE_CUSTOM(r.rep)), `font-size:14px;color:${MUTED}`) +
    P(`This link is just for you and works until ${esc(r.expires)}. Questions? Reply to this email or call 877 566 4052.`, `font-size:13px;color:${MUTED}`));
  const text = [`Hello ${r.customer || "there"},`, "", intro, "",
    "Choose from our four standard Sherwin Williams colours, or Chantilly Lace from Benjamin Moore:",
    ...PAINTS.map((p) => `  ${p.name}, ${p.code} (${p.maker})`), "", NOTE_FINISH, "",
    `Choose your colour and sign: ${r.link}`, "", NOTE_LEAD, NOTE_CUSTOM(r.rep), "",
    `This link works until ${r.expires}. Questions? Reply to this email or call 877 566 4052.`].join("\n");
  return { subject: change ? "Confirm Your Door Paint Colour Change, Grinyer Interior Doors" : "Please Choose Your Door Paint Colour, Grinyer Interior Doors", html, text };
}

export function signedEmail(r: { customer: string; name: string; at: string; ip: string; lines: { doors: string; colour: string }[]; hw: Hw[]; change: boolean }) {
  const rows = r.lines.map((l) => {
    const p = paintOf(l.colour);
    return `<tr><td style="padding:7px 10px;border-bottom:1px solid ${RULE}">${esc(l.doors)}</td>` +
      `<td style="padding:7px 10px;border-bottom:1px solid ${RULE}"><b>${esc(l.colour)}</b>${p ? ", " + esc(p.code) + " (" + esc(p.maker) + ")" : ""}, Semi Gloss</td></tr>`;
  }).join("");
  const hw = r.hw.length ? P("<b>Hardware Changes You Signed For</b><br>" + r.hw.map((h) => "Door " + esc(h.opening) + ": " + esc(h.now || "")).join("<br>")) : "";
  const html = shell(r.change ? "Your Paint Colour Change Is Confirmed" : "Your Paint Colour Is Confirmed",
    P(`Hello ${esc(r.customer || "there")},`) +
    P(r.change ? "Thank you. Your new paint colour is recorded on your order and our team has been told about the change." :
      "Thank you. Your paint colour is recorded on your order.") +
    `<table role="presentation" style="border-collapse:collapse;width:100%;margin:4px 0 16px;font-size:14px;color:${INK}">` +
    `<tr><th align="left" style="padding:7px 10px;border-bottom:2px solid ${RULE};font-size:12px;color:${MUTED};text-transform:uppercase">Doors</th>` +
    `<th align="left" style="padding:7px 10px;border-bottom:2px solid ${RULE};font-size:12px;color:${MUTED};text-transform:uppercase">Paint Colour</th></tr>${rows}</table>` +
    hw +
    P(`Signed electronically by ${esc(r.name)} on ${esc(r.at)}, IP ${esc(r.ip)}.`, `font-size:13px;color:${MUTED}`) +
    P("If anything here is not right, reply to this email or call 877 566 4052.", `font-size:13px;color:${MUTED}`));
  const text = [`Hello ${r.customer || "there"},`, "", r.change ? "Thank you. Your new paint colour is recorded on your order." : "Thank you. Your paint colour is recorded on your order.", "",
    ...r.lines.map((l) => `${l.doors}: ${l.colour}, Semi Gloss`), ...(r.hw.length ? ["", "Hardware: " + r.hw.map((h) => "Door " + h.opening + " " + (h.now || "")).join("; ")] : []), "",
    `Signed electronically by ${r.name} on ${r.at}, IP ${r.ip}.`].join("\n");
  return { subject: (r.change ? "Paint Colour Change Confirmed" : "Paint Colour Confirmed") + ", Grinyer Interior Doors", html, text };
}

export function coEmail(c: { customer: string; jobNo: string; rep: string; tech: string; name: string; at: string;
                              changes: { opening: string; location?: string; was: string; now: string }[]; link: string }) {
  const who = (c.customer || "(no name)") + (c.jobNo ? ", Access Job " + c.jobNo : "");
  const td = `style="padding:6px 10px;border:1px solid ${RULE};vertical-align:top"`;
  const html = shell("Change Order Request: " + who,
    P("The homeowner changed the paint colour by email after it was chosen. Nothing on the signed quote has changed yet: open the review to approve or decline it.") +
    P(`<b>${esc(who)}</b><br>Sold By: ${esc(c.rep || "(none)")}<br>Sent By: ${esc(c.tech || "(none)")}`) +
    `<table style="border-collapse:collapse;font-size:14px;color:${INK};margin:0 0 14px"><tr><th ${td} align="left">Door</th><th ${td} align="left">Change</th>` +
    `<th ${td} align="left">Was</th><th ${td} align="left">Now</th></tr>` +
    c.changes.map((x) => `<tr><td ${td}>${esc(x.opening)}${x.location ? " " + esc(x.location) : ""}</td><td ${td}>Paint Colour</td>` +
      `<td ${td}>${esc(x.was || "(none)")}</td><td ${td}><b>${esc(x.now)}</b></td></tr>`).join("") + `</table>` +
    P(`Signed by email by ${esc(c.name)} on ${esc(c.at)}. The signature is attached.`) + button(c.link, "Review This Change Order"));
  const text = ["The homeowner changed the paint colour by email. Open the review to approve or decline it.", "", who,
    "Sold By: " + (c.rep || "(none)"), "Sent By: " + (c.tech || "(none)"), "",
    ...c.changes.map((x) => `Door ${x.opening}${x.location ? " " + x.location : ""}, Paint Colour: was ${x.was || "(none)"}, now ${x.now}`), "",
    `Signed by email by ${c.name} on ${c.at}.`, "", "Review This Change Order: " + c.link].join("\n");
  return { subject: "Change Order Request: " + who, html, text };
}

// the colour groups on the order now (the same grouping Final Measure shows)
function groupsOf(rows: Record<string, unknown>[]): Group[] {
  const g: Group[] = [];
  for (const r of rows) {
    const c = String(r.paintColour ?? "").trim() || "No colour on the contract";
    let x = g.find((y) => y.colour === c);
    if (!x) g.push(x = { colour: c, doors: [], locations: [] });
    x.doors.push(String(r.opening ?? ""));
    if (String(r.location ?? "").trim()) x.locations.push(String(r.location).trim());
  }
  return g;
}

if (typeof Deno !== "undefined") Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL") ?? "";
    const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const resendKey = Deno.env.get("RESEND_API_KEY") ?? "";
    if (!url || !service) return json({ error: "This function cannot see its own environment. Deploy it again." }, 500);
    const from = Deno.env.get("PAINT_EMAIL_FROM") ?? Deno.env.get("CONTRACT_EMAIL_FROM") ?? Deno.env.get("ORDER_EMAIL_FROM") ?? "onboarding@resend.dev";
    const pageUrl = (Deno.env.get("PAINT_PAGE_URL") ?? "https://measurement.gidc.ca/paint").replace(/#.*$/, "");
    const admin = { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "application/json" };
    const rest = async (what: string, path: string, init: RequestInit = {}) => {
      const r = await call(what, `${url}/rest/v1/${path}`, { ...init, headers: { ...admin, Prefer: "return=representation", ...(init.headers ?? {}) } });
      const t = await r.text();
      if (!r.ok) throw new Error(what + " was refused (" + r.status + "). Run paint-signoff.sql. " + t.slice(0, 200));
      return t ? JSON.parse(t) : null;
    };
    const rpc = (fn: string, args: unknown) => rest(fn, `rpc/${fn}`, { method: "POST", body: JSON.stringify(args) });
    const patch = async (id: string, body: Record<string, unknown>) =>
      ((await rest("update the link", `paint_signoffs?id=eq.${id}`, { method: "PATCH", body: JSON.stringify(body) })) as Row[])[0];
    const sendMail = async (m: Record<string, unknown>) => {
      if (!resendKey) throw new Error("No sending account is set up yet. Add RESEND_API_KEY in Supabase.");
      const r = await call("send", "https://api.resend.com/emails", { method: "POST",
        headers: { Authorization: `Bearer ${resendKey}`, "Content-Type": "application/json" }, body: JSON.stringify({ from, ...m }) });
      if (!r.ok) throw new Error("The email did not send: " + (await r.text().catch(() => "")).slice(0, 300));
    };
    const people = async () => (await rest("the logins", "profiles?select=id,name,email,role,active")) as
      { id: string; name?: string; email?: string; role?: string; active?: boolean }[];
    const ccList = async () => {
      const set = String(Deno.env.get("PAINT_SIGNOFF_CC") ?? "").split(/[,;\s]+/).filter((e) => EMAIL.test(e));
      if (set.length) return uniq(set);
      const p = (await people()).find((x) => /^sanchita\b/i.test(String(x.name ?? "").trim()) && x.active !== false && EMAIL.test(String(x.email ?? "")));
      return p ? uniq([String(p.email)]) : [];
    };

    const body = await req.json().catch(() => ({}));
    const action = String(body?.action ?? "");

    /* ---------- staff ---------- */
    if (["send", "status", "cancel"].includes(action)) {
      const auth = req.headers.get("Authorization") ?? "";
      const meR = auth ? await call("who is calling", `${url}/auth/v1/user`, { headers: { apikey: anon || service, Authorization: auth } }) : null;
      const user = meR && meR.ok ? await meR.json().catch(() => null) : null;
      if (!user?.id) return json({ error: "Sign in again" }, 401);
      const [me] = await rest("your login", `profiles?id=eq.${user.id}&select=id,name,email,role,measure_tech,active`);
      // an allowlist: administrators and Measure Techs, the people who use Final Measure
      if (!me || me.active === false || !(me.role === "admin" || me.measure_tech === true)) return json({ error: "Only administrators and measure techs send the paint sign off" }, 403);
      const oid = String(body?.order_id ?? "");
      if (!/^[0-9a-f-]{36}$/i.test(oid)) return json({ error: "Say which order" }, 400);
      const latest = async () => ((await rest("the latest link", `paint_signoffs?order_id=eq.${oid}&order=sent_at.desc&limit=1&select=*`)) as Row[])[0];

      if (action === "status") { const r = await latest(); return json({ request: r ? publicRow(r) : null }); }

      if (action === "cancel") {
        const open = (await rest("open links", `paint_signoffs?order_id=eq.${oid}&status=eq.sent&select=id`)) as { id: string }[];
        for (const o of open) await patch(o.id, { status: "cancelled" });
        const r = await latest();
        if (r) await rpc("gidc_paint_remote_mark", { p_order: oid, p_pr: { id: r.id, status: r.status, sentAt: r.sent_at, sentTo: r.sent_to } });
        return json({ request: r ? publicRow(r) : null });
      }

      // send
      const to = String(body?.email ?? "").trim();
      if (!EMAIL.test(to)) return json({ error: "Type the homeowner's email address" }, 400);
      const [ord] = await rest("the order", `dealer_orders?id=eq.${oid}&select=id,order_ref,customer_addr,customer_city,form,status`);
      if (!ord) return json({ error: "That order is no longer in the portal" }, 404);
      if (String(ord.status) === "shipped") return json({ error: "That order has shipped" }, 400);
      const form = ord.form ?? {}, fj = form.fromJob ?? {};
      const rows = (form.rows ?? []) as Record<string, unknown>[];
      if (!rows.length) return json({ error: "There are no doors on this order" }, 400);
      const so = form.finalMeasure?.colourSignOff;
      const kind = so && String(so.sig ?? "") ? "change" : "first";
      const hardware = (Array.isArray(body?.hardware) ? body.hardware : []).slice(0, 60).map((h: Hw) => ({
        opening: String(h.opening ?? "").slice(0, 10), location: String(h.location ?? "").slice(0, 60),
        was: String(h.was ?? "").slice(0, 160), now: String(h.now ?? "").slice(0, 160),
        handleType: String(h.handleType ?? "").slice(0, 80), handleStyle: String(h.handleStyle ?? "").slice(0, 80), hwColour: String(h.hwColour ?? "").slice(0, 80) }));
      const cc = (await ccList()).filter((e) => e !== to.toLowerCase());
      const open = (await rest("open links", `paint_signoffs?order_id=eq.${oid}&status=eq.sent&select=id`)) as { id: string }[];
      for (const o of open) await patch(o.id, { status: "cancelled" });
      const secret = newSecret();
      const [row] = (await rest("save the link", "paint_signoffs", { method: "POST", body: JSON.stringify({
        token_hash: await sha256(secret), order_id: oid, kind, job_id: fj.id ?? null,
        customer: String(fj.customer ?? ord.order_ref ?? "").trim() || null,
        address: [ord.customer_addr, ord.customer_city].map((x: unknown) => String(x ?? "").trim()).filter(Boolean).join(", ") || null,
        rep_name: fj.rep ?? null, colours: groupsOf(rows), hardware, sent_to: to, cc,
        sent_by: me.id, sent_by_name: me.name ?? null, sent_by_email: EMAIL.test(String(me.email ?? "")) ? me.email : null,
      }) })) as Row[];
      const link = `${pageUrl}#t=${secret}`;
      const mail = sendEmail({ customer: row.customer ? tc(String(row.customer)) : "", rep: row.rep_name || "your Grinyer sales associate",
                               kind, link, expires: day(row.expires_at) });
      try {
        await sendMail({ to: [to], cc: cc.length ? cc : undefined, reply_to: cc[0] ?? (row.sent_by_email || undefined), ...mail });
      } catch (e) {
        await patch(row.id, { status: "cancelled" }).catch(() => {});
        return json({ error: (e as Error).message + ". Nothing was sent." }, 502);
      }
      await patch(row.id, { emails: [{ kind: "send", at: new Date().toISOString(), to: [to], cc }] });
      await rpc("gidc_paint_remote_mark", { p_order: oid, p_pr: { id: row.id, status: "sent", kind, sentTo: to, cc, sentAt: row.sent_at,
        sentBy: me.name ?? "", openedAt: null, signedAt: null, name: null } });
      return json({ request: publicRow(row), cc });
    }

    /* ---------- the homeowner ---------- */
    if (action === "open" || action === "sign") {
      const secret = String(body?.token ?? "");
      if (!/^[A-Za-z0-9_-]{40,60}$/.test(secret)) return json({ error: "This link is not complete. Open it from the email again." }, 400);
      let [r] = (await rest("find the link", `paint_signoffs?token_hash=eq.${await sha256(secret)}&limit=1&select=*`)) as Row[];
      if (!r) return json({ error: "This link is not recognised. Open it from the latest email, or call 877 566 4052." }, 404);
      if (r.status === "cancelled") return json({ error: "This link was replaced by a newer one. Please use the latest email from Grinyer, or call 877 566 4052.", gone: true }, 410);
      if (r.status === "sent" && new Date(r.expires_at).getTime() < Date.now())
        return json({ error: "This link has expired. Please call 877 566 4052 and we will send a new one.", gone: true }, 410);
      const view = () => ({ customer: r.customer, address: r.address, rep: r.rep_name || "your Grinyer sales associate", kind: r.kind,
        colours: r.colours.map((g) => ({ colour: g.colour, doors: g.doors, locations: g.locations, keep: keepable(g.colour) })),
        hardware: r.hardware.map((h) => ({ opening: h.opening, location: h.location, was: h.was, now: h.now })),
        paints: PAINTS, status: r.status, signedAt: r.signed_at, name: r.signer_name, picks: r.picks, expiresAt: r.expires_at });

      if (action === "open") {
        if (!r.opened_at && r.status === "sent") {
          r = await patch(r.id, { opened_at: new Date().toISOString() });
          await rpc("gidc_paint_remote_mark", { p_order: r.order_id, p_pr: { id: r.id, openedAt: r.opened_at } }).catch(() => {});
        }
        return json(view());
      }

      // sign
      if (r.status !== "sent") return json({ ...view(), already: true });
      const name = String(body?.name ?? "").trim().slice(0, 120);
      const sig = String(body?.sig ?? "");
      const picks = Array.isArray(body?.picks) ? body.picks : [];
      if (!name) return json({ error: "Type your name" }, 400);
      if (!/^data:image\/png;base64,[A-Za-z0-9+/=]+$/.test(sig) || sig.length > MAX_SIG) return json({ error: "Sign in the box" }, 400);
      if (picks.length !== r.colours.length) return json({ error: "Choose a colour for every group of doors" }, 400);
      const chosen = r.colours.map((g, i) => {
        const to = String(picks[i] ?? "").trim();
        const ok = paintOf(to) ? paintOf(to)!.name : (keepable(g.colour) && to.toLowerCase() === g.colour.toLowerCase() ? g.colour : "");
        return { colour: g.colour, doors: g.doors, to: ok };
      });
      if (chosen.some((c) => !c.to)) return json({ error: "Choose a colour for every group of doors" }, 400);
      r = await patch(r.id, { status: "signed", signer_name: name, sig, picks: chosen, signed_at: new Date().toISOString(),
                              signer_ip: ipOf(req), signer_agent: (req.headers.get("user-agent") ?? "").slice(0, 300) });
      const applied = await rpc("gidc_paint_remote_apply", { p_id: r.id });
      const emails = [...(r.emails ?? [])];

      // the homeowner's copy, Sanchita and whoever sent it copied
      const lines = chosen.map((c) => ({ doors: "Door" + (c.doors.length > 1 ? "s " : " ") + c.doors.join(", "), colour: c.to }));
      try {
        const m = signedEmail({ customer: r.customer ? tc(r.customer) : "", name, at: when(r.signed_at), ip: ipOf(req), lines, hw: r.hardware, change: r.kind === "change" });
        const cc = uniq([...(r.cc ?? []), r.sent_by_email ?? ""]).filter((e) => e !== r.sent_to.toLowerCase());
        await sendMail({ to: [r.sent_to], cc: cc.length ? cc : undefined, reply_to: (r.cc ?? [])[0] || undefined, ...m });
        emails.push({ kind: "signed", at: new Date().toISOString(), to: [r.sent_to], cc });
      } catch (e) { console.log("signed email: " + (e as Error).message); }

      // a later change: the change order group and the salesperson, the way send-change-order does it
      if (applied?.co_id) {
        try {
          const [c] = await rest("the change order", `change_orders?id=eq.${applied.co_id}&select=*`);
          const [set] = await rest("the change order group", "change_order_settings?id=eq.1&select=group_email");
          const ppl = await people();
          const byName = (n: unknown) => { const k = String(n ?? "").trim().toLowerCase();
            return k ? ppl.find((p) => String(p.name ?? "").trim().toLowerCase() === k && p.active !== false && EMAIL.test(String(p.email ?? ""))) : undefined; };
          const rep = byName(c.rep_name);
          const [ord] = await rest("the order", `dealer_orders?id=eq.${r.order_id}&select=form`);
          const review = (Deno.env.get("CHANGE_ORDER_REVIEW_URL") ?? "https://measurement.gidc.ca/").replace(/#.*$/, "") + "#co=" + encodeURIComponent(c.id);
          const m = coEmail({ customer: c.customer ?? "", jobNo: String(ord?.form?.fromJob?.order_no ?? ""), rep: c.rep_name ?? "", tech: c.sent_by_name ?? "",
                              name, at: when(r.signed_at), changes: c.changes, link: review });
          const to = uniq([String(set?.group_email ?? "changeorder@grinyer.ca")]);
          const cc = uniq([rep?.email ?? "", ...(r.cc ?? [])]).filter((e) => !to.includes(e));
          const b64 = /^data:image\/png;base64,(.+)$/.exec(sig)?.[1];
          await sendMail({ to, cc: cc.length ? cc : undefined, ...m, attachments: b64 ? [{ filename: "Customer Sign Off.png", content: b64 }] : undefined });
          await rest("note the change order email", `change_orders?id=eq.${c.id}`, { method: "PATCH",
            body: JSON.stringify({ emails: (c.emails ?? []).concat([{ kind: "request", at: new Date().toISOString(), to, cc }]) }) });
        } catch (e) { console.log("change order email: " + (e as Error).message); }
      }
      r = await patch(r.id, { emails });
      return json({ ...view(), done: true });
    }

    return json({ error: "Unknown action" }, 400);
  } catch (e) {
    console.log("fell over: " + ((e as Error)?.message ?? e));
    return json({ error: (e as Error)?.message ?? "Something went wrong" }, 500);
  }
});
