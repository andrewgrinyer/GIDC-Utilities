// Supabase Edge Function: finish-size-alert
//
// Andrew, 26 December 2026: the size check at Initial Sand on the Finishing
// screen (tools site). A door still off after Measure Again goes on Quality
// Hold, and a valance, bump stop or floor strip answered No twice goes back
// to Cutting as a remake. Either way Brendan, Nathan and Andrew get an email.
//
// The screen first records the check (finish_size_check() or
// finish_trim_check() in sql/finishing-size-check.sql) and then calls this
// with its id. This reads the row AS THE CALLER, so only somebody allowed on
// the Finishing screen can have it sent, sends one email, and stamps it
// (finish_size_emailed), so a check is never emailed twice.
//
// Deploy: named exactly finish-size-alert, Verify JWT on.
//
// Secrets it reads, under Edge Functions, Secrets:
//   RESEND_API_KEY   already set for the order emails
//   SIZE_ALERT_TO    optional, defaults to brendan@grinyer.ca,nathan@grinyer.ca,andrew@grinyer.ca
//   SIZE_ALERT_FROM  optional, falls back to MISCUT_ALERT_FROM, then ORDER_EMAIL_FROM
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

/* inches with the nearest 1/16, the way the shop writes them: 29 3/4" */
function inch(v: unknown) {
  const n = Number(v);
  if (!isFinite(n) || n <= 0) return "";
  let whole = Math.floor(n), six = Math.round((n - whole) * 16);
  if (six === 16) { whole++; six = 0; }
  if (!six) return `${whole}"`;
  let a = six, b = 16;
  while (a % 2 === 0) { a /= 2; b /= 2; }
  return `${whole} ${a}/${b}"`;
}
const size = (w: unknown, h: unknown) => (inch(w) && inch(h) ? `${inch(w)} x ${inch(h)}` : "");

const when = (v: unknown, withTime = true) => {
  const d = v ? new Date(String(v)) : new Date();
  if (isNaN(d.getTime())) return "";
  return d.toLocaleString("en-CA", {
    timeZone: "America/Toronto", weekday: "short", year: "numeric", month: "short", day: "numeric",
    ...(withTime ? { hour: "numeric", minute: "2-digit" } : {}),
  });
};
type Check = {
  id: number; kind: string; access_order_id: number; order_no: string | null; client: string | null;
  label: string | null; answers: Record<string, any>; result: string; problem: string | null;
  by_name: string | null; made_at: string; emailed_at: string | null;
};

/* the answers the screen kept, one line each: "Width: drawing 36", measured 35 3/4", then 35 3/4"" */
function answerRows(a: Record<string, any>): [string, string][] {
  const out: [string, string][] = [];
  for (const item of Array.isArray(a?.items) ? a.items : []) {
    const name = String(item?.name ?? "");
    if (!name) continue;
    if (item.kind === "yn") {
      const want = item.want == null ? "" : `should be ${item.want ? "Yes" : "No"}, `;
      out.push([name, `${want}answered ${(item.got ?? []).map((g: boolean) => (g ? "Yes" : "No")).join(", then ") || "nothing"}${item.show ? ` (${item.show})` : ""}`]);
    } else {
      const got = (item.got ?? []).map((g: number) => inch(g) || String(g)).join(", then ");
      out.push([name, `${item.want != null ? `drawing ${inch(item.want) || item.want}, ` : ""}measured ${got || "nothing"}${item.ok === false ? "  (OFF)" : ""}`]);
    }
  }
  return out;
}

function emailFor(m: Check) {
  const hold = m.result === "hold";
  const title = hold ? "Quality Hold: Size Check" : "Trim Remake: Size Check";
  const rows: [string, string][] = [
    ["Job", `${show(m.order_no)}  ${show(m.client)}`],
    [m.kind === "trim" ? "Piece" : "Door", show(m.label)],
    ["What is wrong", show(m.problem)],
    ...answerRows(m.answers || {}),
    ["Checked by", show(m.by_name)],
    ["When", when(m.made_at)],
  ];
  const what = hold
    ? "This door was measured at Initial Sand and is still off after Measure Again. It is on Quality Hold and cannot be primed until an admin takes it off hold on the QC Hold tab of the Finishing screen."
    : "This trim piece was checked at Initial Sand and is not the size on the drawing (answered No twice). It goes back to Cutting as a remake: it shows as not cut on the Cutting screen again.";
  const subject = `${title}: ${show(m.label)}, Job ${show(m.order_no)} ${show(m.client)}`;
  const tr = (k: string, v: string) =>
    `<tr><td style="padding:7px 14px 7px 0;color:#6E6E76;font-size:13px;vertical-align:top;white-space:nowrap">${esc(k)}</td>` +
    `<td style="padding:7px 0;font-size:15px;color:#17171A">${esc(v)}</td></tr>`;
  const colour = hold ? "#B45309" : "#B91C1C";
  const html =
    `<div style="font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;max-width:620px;margin:0 auto">` +
      `<div style="border:3px solid ${colour};border-radius:6px;padding:22px 24px">` +
        `<h1 style="font-size:21px;margin:0 0 6px;color:${colour}">${esc(title)}</h1>` +
        `<p style="margin:0 0 18px;color:#17171A;font-size:15px">${esc(what)}</p>` +
        `<table style="border-collapse:collapse;width:100%">${rows.map(([k, v]) => tr(k, v)).join("")}</table>` +
      `</div>` +
      `<p style="color:#8E8E99;font-size:12px;margin:14px 2px 0">Sent by the GIDC Finishing screen. Replying changes nothing.</p>` +
    `</div>`;
  const text = [title.toUpperCase(), "", what, "", ...rows.map(([k, v]) => `${(k + ":").padEnd(24)}${v}`)].join("\n");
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

    const got = await call("read it", `${url}/rest/v1/finish_size_checks?select=*&id=eq.${id}&emailed_at=is.null&result=neq.pass`,
      { headers: asCaller });
    if (!got.ok) return json({ error: "Could not read the check", detail: await got.text() }, 500);
    const rows = (await got.json()) as Check[];
    if (!rows.length) return json({ ok: true, sent: 0 });

    const from = Deno.env.get("SIZE_ALERT_FROM") ?? Deno.env.get("MISCUT_ALERT_FROM") ?? Deno.env.get("ORDER_EMAIL_FROM") ?? "onboarding@resend.dev";
    const to = (Deno.env.get("SIZE_ALERT_TO") ?? "brendan@grinyer.ca,nathan@grinyer.ca,andrew@grinyer.ca")
      .split(",").map((s) => s.trim()).filter(Boolean);
    const mail = emailFor(rows[0]);
    const r = await call("resend", "https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: `Bearer ${resendKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({ from, to, subject: mail.subject, html: mail.html, text: mail.text }),
    });
    if (!r.ok) {
      const why = (await r.text().catch(() => "")).slice(0, 300);
      return json({ error: `The check is saved but the email to ${to.join(", ")} would not send. Tell them directly.`, detail: why }, 502);
    }
    await call("stamp it", `${url}/rest/v1/rpc/finish_size_emailed`,
      { method: "POST", headers: asCaller, body: JSON.stringify({ p_id: id, p_note: "to " + to.join(", ") }) }).catch(() => {});
    return json({ ok: true, sent: 1, to });
  } catch (e) {
    console.log("fell over: " + ((e as Error)?.message ?? e));
    return json({ error: (e as Error)?.message ?? "Something went wrong" }, 500);
  }
});
