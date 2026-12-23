// Supabase Edge Function: send-change-order   (Final Measure 1.29,
// Quotation Utility 2.99.21, sql/change-orders.sql)
//
// Andrew, 19 Dec 2026: a paint colour or hardware change made in Final
// Measure issues a change order that goes to the change order group and
// copies the salesperson. This function sends those emails:
//
//   kind "request"   Final Measure filed a change order request. To the
//                    change order group, copy to the salesperson, with the
//                    customer's sign off from the house attached and a link
//                    that opens the review in the Quotation Utility.
//   kind "decision"  Somebody approved it, sent it to the customer to sign,
//                    or declined it. To the change order group, copy to the
//                    salesperson and the measure tech who filed it.
//
// Who may call it: a signed in login. A request may be sent by an
// administrator or a Measure Tech; a decision by an administrator or the
// Change Order tick (the same lists as the database helpers). The caller
// only names the request: who it goes to and what it says come from the
// database, so it cannot be used to mail anybody else. Each kind is sent
// once per request (change_orders.emails keeps what went out).
//
// The salesperson is the job's Sales Rep name matched to the login with
// that name (Andrew), else the login that made the job.
//
// Deploy: Supabase dashboard, Edge Functions, Deploy a new function, Via
//         Editor, named exactly send-change-order. Paste this in. Leave
//         Verify JWT on: only signed in people may call it.
//
// Secrets it reads (Edge Functions, Secrets). Nothing new to add:
//   RESEND_API_KEY              already set for the order emails
//   CHANGE_ORDER_EMAIL_FROM     optional, falls back to ORDER_EMAIL_FROM
//   CHANGE_ORDER_REVIEW_URL     optional, defaults to https://measurement.gidc.ca/
// The group's address is in the database (change_order_settings,
// changeorder@grinyer.ca).
//
// No imports, on purpose (see send-goback).

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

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
const show = (v: unknown) => String(v ?? "").trim() || "(none)";
const when = (v: unknown) => {
  const d = new Date(String(v ?? ""));
  return isNaN(d.getTime()) ? "" : d.toLocaleString("en-CA", {
    timeZone: "America/Toronto", year: "numeric", month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });
};
const money = (v: unknown) => typeof v === "number" || (typeof v === "string" && v.trim() !== "" && !isNaN(Number(v)))
  ? "$" + Number(v).toLocaleString("en-CA", { minimumFractionDigits: 2, maximumFractionDigits: 2 }) : "";

export type Change = { opening: string; location?: string; kind: "colour" | "hardware"; was: string; now: string };
export type ChangeOrder = {
  id: string; order_id: string; job_id: string | null; status: string; changes: Change[];
  sign_off: { name?: string; at?: string; by?: string; sig?: string } | null;
  customer: string | null; rep_name: string | null; sent_by: string | null; sent_by_name: string | null;
  created_at: string; decided_by_name: string | null; decided_at: string | null; reason: string | null;
  price_was: number | null; price_now: number | null; contract_rev: number | null;
  emails: { kind: string; at: string; to: string[]; cc: string[] }[];
};

const KIND_WORD = { colour: "Paint Colour", hardware: "Hardware" } as Record<string, string>;
const DECISION = {
  approved: "Approved, No Price Change",
  sent_to_sign: "Approved and Sent to the Customer to Sign",
  declined: "Declined",
} as Record<string, string>;
const stop = (s: string) => s.replace(/\.+$/, "") + ".";   // "10:00 a.m." ends a sentence once
const revLabel = (r: number | null) => r ? "Change Order " + String(r).padStart(3, "0") : "";

// the email itself, kept apart so it can be checked without sending
export function emailFor(c: ChangeOrder, kind: "request" | "decision", jobNo: string, reviewUrl: string) {
  const who = show(c.customer) + (jobNo ? ", Access Job " + jobNo : "");
  const link = reviewUrl.replace(/#.*$/, "") + "#co=" + encodeURIComponent(c.id);
  const td = 'style="padding:6px 10px;border:1px solid #ddd;vertical-align:top"';
  const table = `<table style="border-collapse:collapse;font:14px Arial,sans-serif">` +
    `<tr><th ${td} align="left">Door</th><th ${td} align="left">Change</th><th ${td} align="left">Was</th><th ${td} align="left">Now</th></tr>` +
    c.changes.map((x) => `<tr><td ${td}>${esc(x.opening)}${x.location ? " " + esc(x.location) : ""}</td><td ${td}>${esc(KIND_WORD[x.kind] ?? x.kind)}</td>` +
      `<td ${td}>${esc(show(x.was))}</td><td ${td}><b>${esc(show(x.now))}</b></td></tr>`).join("") + `</table>`;
  const lines = c.changes.map((x) => "Door " + x.opening + (x.location ? " " + x.location : "") + ", " +
    (KIND_WORD[x.kind] ?? x.kind) + ": was " + show(x.was) + ", now " + show(x.now));
  const so = c.sign_off ?? {};
  const signed = so.name ? stop("Signed for by " + so.name + " at the house" + (so.at ? " on " + when(so.at) : "")) : "";
  const btn = (t: string) => `<p><a href="${esc(link)}" style="display:inline-block;background:#B5121B;color:#fff;` +
    `text-decoration:none;font:bold 15px Arial,sans-serif;padding:10px 18px;border-radius:8px">${esc(t)}</a></p>`;

  if (kind === "request") {
    const subject = "Change Order Request: " + who;
    const intro = "A paint colour or hardware change was made at the final measure. " +
      "Nothing on the signed quote has changed yet: open the review to approve or decline it.";
    const text = [intro, "", who, "Sold By: " + show(c.rep_name), "Measured By: " + show(c.sent_by_name) + ", " + when(c.created_at),
      signed, "", ...lines, "", "Review This Change Order: " + link].join("\n");
    const html = `<p>${esc(intro)}</p><p><b>${esc(who)}</b><br>Sold By: ${esc(show(c.rep_name))}<br>` +
      `Measured By: ${esc(show(c.sent_by_name))}, ${esc(when(c.created_at))}</p>${table}` +
      (signed ? `<p>${esc(signed)} The customer's signature is attached.</p>` : "") +
      btn("Review This Change Order");
    return { subject, text, html };
  }

  const what = DECISION[c.status] ?? c.status;
  const subject = "Change Order " + (c.status === "declined" ? "Declined" : "Approved") + ": " + who;
  const head = stop(what + " by " + show(c.decided_by_name) + " on " + when(c.decided_at));
  const after = c.status === "approved"
    ? "The quote is updated and " + (revLabel(c.contract_rev) || "the change order") +
      " was issued with the customer's signature from the house and emailed to the customer."
    : c.status === "sent_to_sign"
    ? "The quote is updated and repriced, and " + (revLabel(c.contract_rev) || "the change order") +
      " was emailed to the customer to sign."
    : "The quote is not changed. The dealer portal order is back to the colour on the contract.";
  const price = c.price_was != null || c.price_now != null
    ? "Price on the contract " + money(c.price_was) + ", with the changes " + money(c.price_now) + "." : "";
  const text = [head, after, c.reason ? "Reason: " + c.reason : "", price, "", who, "Sold By: " + show(c.rep_name),
    "Measured By: " + show(c.sent_by_name), "", ...lines, "", "Open the change order: " + link].filter((l, i, a) => l || a[i - 1]).join("\n");
  const html = `<p><b>${esc(head)}</b></p><p>${esc(after)}</p>` +
    (c.reason ? `<p style="background:#FFF4E0;border:1px solid #F0D3A0;border-radius:6px;padding:10px 12px">Reason: ${esc(c.reason)}</p>` : "") +
    (price ? `<p>${esc(price)}</p>` : "") +
    `<p><b>${esc(who)}</b><br>Sold By: ${esc(show(c.rep_name))}<br>Measured By: ${esc(show(c.sent_by_name))}</p>${table}` +
    btn("Open the Change Order");
  return { subject, text, html };
}

const okEmail = (e: unknown) => typeof e === "string" && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e.trim());
const uniq = (a: string[]) => [...new Set(a.map((x) => x.trim().toLowerCase()))].filter(okEmail);

if (typeof Deno !== "undefined") Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL") ?? "";
    const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const resendKey = Deno.env.get("RESEND_API_KEY") ?? "";
    if (!url || !service) return json({ error: "This function cannot see its own environment. Deploy it again." }, 500);
    if (!resendKey) return json({ error: "No sending account is set up yet. Add RESEND_API_KEY in Supabase." }, 400);

    const body = await req.json().catch(() => ({}));
    const id = String(body?.id ?? "");
    const kind = body?.kind === "decision" ? "decision" : body?.kind === "request" ? "request" : "";
    if (!/^[0-9a-f-]{36}$/i.test(id) || !kind) return json({ error: "Say which change order, and request or decision" }, 400);

    // who is calling
    const auth = req.headers.get("Authorization") ?? "";
    if (!auth) return json({ error: "Not signed in" }, 401);
    const meR = await call("who is calling", `${url}/auth/v1/user`, { headers: { apikey: anon || service, Authorization: auth } });
    const user = meR.ok ? await meR.json().catch(() => null) : null;
    if (!user?.id) return json({ error: "Not signed in" }, 401);
    const asAdmin = { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "application/json" };
    const get = async (what: string, path: string) => {
      const r = await call(what, `${url}/rest/v1/${path}`, { headers: asAdmin });
      if (!r.ok) throw new Error(what + " could not be read (" + r.status + "). Run change-orders.sql.");
      return await r.json();
    };
    const [me] = await get("your login", `profiles?id=eq.${user.id}&select=*`);
    const may = kind === "request" ? !!me && (me.role === "admin" || me.measure_tech === true)
                                   : !!me && (me.role === "admin" || me.change_order === true);
    if (!may) return json({ error: kind === "request" ? "Only administrators and measure techs send change order requests"
                                                      : "Only an administrator or the change order group sends a decision" }, 403);

    const [c] = (await get("the change order", `change_orders?id=eq.${id}&select=*`)) as ChangeOrder[];
    if (!c) return json({ error: "That change order is not there" }, 404);
    if (kind === "decision" && !DECISION[c.status]) return json({ error: "This change order has not been decided yet" }, 400);
    if (kind === "request" && c.status === "replaced") return json({ error: "A newer request replaced this one" }, 400);
    if ((c.emails ?? []).some((e) => e.kind === kind)) return json({ already: true });

    // who it goes to, all from the database
    const [set] = await get("the change order group", "change_order_settings?id=eq.1&select=group_email");
    const group = String(set?.group_email ?? "changeorder@grinyer.ca");
    const people = await get("the logins", "profiles?select=id,name,email,active");
    const byName = (n: unknown) => {
      const k = String(n ?? "").trim().toLowerCase();
      return k ? people.find((p: { name?: string; email?: string; active?: boolean }) =>
        String(p.name ?? "").trim().toLowerCase() === k && p.active !== false && okEmail(p.email)) : null;
    };
    let rep = byName(c.rep_name);
    let jobNo = "";
    if (c.job_id) {
      const [job] = await get("the job", `jobs?id=eq.${encodeURIComponent(c.job_id)}&select=owner,owner_name`);
      if (!rep && job) rep = people.find((p: { id: string; email?: string }) => p.id === job.owner && okEmail(p.email)) ?? byName(job.owner_name);
    }
    const [ord] = await get("the order", `dealer_orders?id=eq.${c.order_id}&select=form`);
    jobNo = String(ord?.form?.fromJob?.order_no ?? "");
    const tech = c.sent_by ? people.find((p: { id: string; email?: string }) => p.id === c.sent_by && okEmail(p.email)) : null;

    const to = uniq([group]);
    const cc = uniq([rep?.email ?? "", ...(kind === "decision" ? [tech?.email ?? ""] : [])]).filter((e) => !to.includes(e));
    const mail = emailFor(c, kind, jobNo, Deno.env.get("CHANGE_ORDER_REVIEW_URL") ?? "https://measurement.gidc.ca/");
    const attachments: { filename: string; content: string }[] = [];
    const sig = String(c.sign_off?.sig ?? "");
    const m = /^data:image\/png;base64,([A-Za-z0-9+/=]+)$/.exec(sig);
    if (kind === "request" && m && m[1].length < 4_000_000) attachments.push({ filename: "Customer Sign Off.png", content: m[1] });
    const from = Deno.env.get("CHANGE_ORDER_EMAIL_FROM") ?? Deno.env.get("ORDER_EMAIL_FROM") ?? "onboarding@resend.dev";

    const r = await call("send", "https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: `Bearer ${resendKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({ from, to, cc: cc.length ? cc : undefined, subject: mail.subject, text: mail.text, html: mail.html,
                             attachments: attachments.length ? attachments : undefined }),
    });
    if (!r.ok) {
      const why = (await r.text().catch(() => "")).slice(0, 400);
      return json({ error: "The email did not send: " + why }, 502);
    }
    const log = (c.emails ?? []).concat([{ kind, at: new Date().toISOString(), to, cc }]);
    await call("note it", `${url}/rest/v1/change_orders?id=eq.${id}`, {
      method: "PATCH", headers: asAdmin, body: JSON.stringify({ emails: log }) });
    return json({ sent: true, to, cc, rep: rep?.name ?? null });
  } catch (e) {
    console.log("fell over: " + ((e as Error)?.message ?? e));
    return json({ error: (e as Error)?.message ?? "Something went wrong" }, 500);
  }
});
