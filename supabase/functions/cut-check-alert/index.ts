// Supabase Edge Function: cut-check-alert
//
// Andrew, 22 December: the CNC door check on the Cutting screen (tools site)
// opens after the first door cut on the CNC each day and then every 15 doors.
// Problem Found turns the screen red ("HOLD FOR ASSISTANCE, Contact Andrew
// Grinyer") and asks where the problem is. This emails Andrew: the job, the
// door and where the problem is. If nobody says where within a minute, the
// screen calls this anyway and the email says the place was not picked yet;
// once somebody picks, a second email says where.
//
// The screen records the hold first (cut_check_problem / cut_check_where in
// sql/cut-door-checks.sql) and then calls this with the check's id. This reads
// the row AS THE CALLER, so only somebody allowed on the Cutting screen can
// have it sent, and stamps what it sent (cut_check_emailed), so the same news
// is never emailed twice.
//
// Deploy: named exactly cut-check-alert, Verify JWT on.
//
// Secrets it reads, under Edge Functions, Secrets:
//   RESEND_API_KEY    already set for the order emails
//   CHECK_ALERT_TO    optional, defaults to andrew@grinyer.ca
//   CHECK_ALERT_FROM  optional, falls back to MISCUT_ALERT_FROM, then ORDER_EMAIL_FROM
//
// No imports, on purpose, the same as cut-bore-alert.

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

async function call(what: string, url: string, init: RequestInit, ms = 20000) {
  const stop = new AbortController();
  const timer = setTimeout(() => stop.abort(), ms);
  try {
    const r = await fetch(url, { ...init, signal: stop.signal });
    console.log(`${what}: ${r.status}`);
    return r;
  } catch (e) {
    throw new Error(`${what} failed: ${(e as Error)?.message ?? e}`);
  } finally {
    clearTimeout(timer);
  }
}

const esc = (v: unknown) =>
  String(v ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c] as string));
const show = (v: unknown) => { const s = String(v ?? "").trim(); return s || "not set"; };
const when = (v: unknown) => {
  const d = v ? new Date(String(v)) : new Date();
  if (isNaN(d.getTime())) return "";
  return d.toLocaleString("en-CA", { timeZone: "America/Toronto", weekday: "short", month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });
};

type Check = {
  id: number; seq: number; order_no: string | null; client: string | null; opening: string | null; position: string | null;
  door: Record<string, any>; state: string; problems: string[]; checked_name: string | null; problem_at: string | null;
  emailed_at: string | null; emailed_problems: string[] | null;
};

function emailFor(c: Check) {
  const d = c.door || {}, p = d.panel || {};
  const doubles = [2, 7, 8].includes(Number(d.type_id));
  const doorName = (`Door ${show(c.opening)} ${c.position ?? ""}` + (doubles ? (p.active ? " (Active)" : " (Passive)") : "")).trim();
  const where = c.problems && c.problems.length ? c.problems.join(", ") : "Not picked yet. Somebody pressed Problem Found but has not said where.";
  const rows: [string, string][] = [
    ["Problem", where],
    ["Job", `${show(c.order_no)}  ${show(c.client)}`],
    ["Door", doorName],
    ["Location", show(d.location)],
    ["Door type", show(d.type)],
    ["Style", show(p.style || d.style_list)],
    ["Check", c.seq === 1 ? "First CNC door today" : `CNC door ${c.seq} today`],
    ["Pressed by", show(c.checked_name)],
    ["When", when(c.problem_at)],
  ];
  const subject = `HOLD FOR ASSISTANCE: ${c.problems && c.problems.length ? c.problems.join(", ") : "Problem Found"} · Job ${show(c.order_no)} ${show(c.client)}, ${doorName}`;
  const tr = (k: string, v: string) =>
    `<tr><td style="padding:7px 14px 7px 0;color:#6E6E76;font-size:13px;vertical-align:top;white-space:nowrap">${esc(k)}</td>` +
    `<td style="padding:7px 0;font-size:15px;color:#17171A${k === "Problem" ? ";font-weight:700;color:#C00000" : ""}">${esc(v)}</td></tr>`;
  const html =
    `<div style="font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;max-width:620px;margin:0 auto">` +
      `<div style="border:3px solid #C00000;border-radius:6px;padding:22px 24px">` +
        `<h1 style="font-size:22px;margin:0 0 6px;color:#C00000">Hold For Assistance: CNC Door Check</h1>` +
        `<p style="margin:0 0 18px;color:#17171A;font-size:15px">Problem Found on the CNC door check. The Cutting screen is red and the CNC is on hold until an admin clears it ` +
          `(on the Cutting screen, from any device, tools.gidc.ca/cutting/).</p>` +
        `<table style="border-collapse:collapse;width:100%">${rows.map(([k, v]) => tr(k, v)).join("")}</table>` +
      `</div>` +
      `<p style="color:#8E8E99;font-size:12px;margin:14px 2px 0">Sent by the GIDC Cutting screen. Replying changes nothing.</p>` +
    `</div>`;
  const text = ["HOLD FOR ASSISTANCE: CNC DOOR CHECK", "",
    "Problem Found on the CNC door check. The CNC is on hold until an admin clears it on the Cutting screen (tools.gidc.ca/cutting/).", "",
    ...rows.map(([k, v]) => `${(k + ":").padEnd(14)}${v}`)].join("\n");
  return { subject, html, text };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL") ?? "";
    const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    const resendKey = Deno.env.get("RESEND_API_KEY") ?? "";
    if (!url || !anon) return json({ error: "This function cannot see its own environment. Deploy it again." }, 500);
    if (!resendKey) return json({ error: "No sending account is set up yet. Add RESEND_API_KEY in Supabase." }, 400);
    const auth = req.headers.get("Authorization") ?? "";
    if (!auth) return json({ error: "Not signed in" }, 401);
    let body: { id?: number };
    try { body = await req.json(); } catch { return json({ error: "Bad request" }, 400); }
    const id = Number(body.id);
    if (!Number.isInteger(id) || id <= 0) return json({ error: "Which check?" }, 400);
    const asCaller = { apikey: anon, Authorization: auth, "Content-Type": "application/json" };

    const got = await call("read it", `${url}/rest/v1/cut_door_checks?select=*&id=eq.${id}&state=eq.problem`, { headers: asCaller });
    if (!got.ok) return json({ error: "Could not read the check", detail: await got.text() }, 500);
    const rows = (await got.json()) as Check[];
    if (!rows.length) return json({ ok: true, sent: 0 });
    const c = rows[0];
    const now = JSON.stringify(c.problems || []), before = JSON.stringify(c.emailed_problems || []);
    // already told: the same news, or a "not picked yet" after a real place went out
    if (c.emailed_at && (now === before || !(c.problems || []).length)) return json({ ok: true, sent: 0 });

    const from = Deno.env.get("CHECK_ALERT_FROM") ?? Deno.env.get("MISCUT_ALERT_FROM") ?? Deno.env.get("ORDER_EMAIL_FROM") ?? "onboarding@resend.dev";
    const to = (Deno.env.get("CHECK_ALERT_TO") ?? "andrew@grinyer.ca").split(",").map((s) => s.trim()).filter(Boolean);
    const mail = emailFor(c);
    const r = await call("resend", "https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: `Bearer ${resendKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({ from, to, subject: mail.subject, html: mail.html, text: mail.text }),
    });
    if (!r.ok) {
      const why = (await r.text().catch(() => "")).slice(0, 300);
      return json({ error: `The hold is saved but the email to ${to.join(", ")} would not send. Phone Andrew.`, detail: why }, 502);
    }
    await call("stamp it", `${url}/rest/v1/rpc/cut_check_emailed`,
      { method: "POST", headers: asCaller, body: JSON.stringify({ p_id: id, p_problems: c.problems || [], p_note: "to " + to.join(", ") }) }).catch(() => {});
    return json({ ok: true, sent: 1, to });
  } catch (e) {
    console.log("fell over: " + ((e as Error)?.message ?? e));
    return json({ error: (e as Error)?.message ?? "Something went wrong" }, 500);
  }
});
