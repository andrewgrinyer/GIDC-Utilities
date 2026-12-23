// Supabase Edge Function: cut-miscut-alert
//
// Andrew, 18 December: a door cut wrong on the Cutting screen (tools site)
// emails Ashley and Andrew to order a replacement door, with everything
// needed to order it, and the order's next booked install so the install
// side knows the order is short a door.
//
// The screen first records the mis-cut (cut_miscut() in sql/cut-miscuts.sql)
// and then calls this with its id. This reads the row AS THE CALLER, so only
// somebody allowed on the Cutting screen can have it sent, sends one email,
// and stamps it (cut_miscut_emailed), so a mis-cut is never emailed twice.
//
// Deploy: named exactly cut-miscut-alert, Verify JWT on (the screen sends
// the signed in person's token).
//
// Secrets it reads, under Edge Functions, Secrets:
//   RESEND_API_KEY     already set for the order emails
//   MISCUT_ALERT_TO    optional, defaults to ashley@grinyer.ca,andrew@grinyer.ca
//   MISCUT_ALERT_FROM  optional, falls back to ORDER_EMAIL_FROM
//
// No imports, on purpose, the same as customs-void-alert.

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
/* the board keeps the install time as shop time with no zone */
const installWhen = (v: unknown) => {
  const s = String(v ?? "");
  const m = s.match(/^(\d{4})-(\d\d)-(\d\d)[T ](\d\d):(\d\d)/);
  if (!m) return "";
  const d = new Date(Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5]));
  return d.toLocaleString("en-CA", { timeZone: "UTC", weekday: "short", month: "short", day: "numeric",
    year: "numeric", hour: "numeric", minute: "2-digit" });
};

type Miscut = {
  id: number; access_order_id: number; order_no: string | null; client: string | null;
  opening: string | null; position: string | null; door: Record<string, any>;
  reason: string; note: string | null; reported_name: string | null; reported_at: string;
  install_at: string | null; install_truck: string | null; emailed_at: string | null; state: string;
};

function emailFor(m: Miscut) {
  const d = m.door || {}, p = d.panel || {};
  const core = /^h/i.test(d.core || "") ? "Hollow Core" : /^s/i.test(d.core || "") ? "Solid Core" : show(d.core);
  const doubles = [2, 7, 8].includes(Number(d.type_id));
  const doorName = `Door ${show(m.opening)} ${m.position ?? ""}` +
    (doubles ? (p.active ? " (Active)" : " (Passive)") : "");
  const rows: [string, string][] = [
    ["Job", `${show(m.order_no)}  ${show(m.client)}`],
    ["Door", doorName.trim()],
    ["Location", show(d.location)],
    ["Door type", show(d.type)],
    ["Style", show(p.style || d.style_list)],
    ["Core", core],
    ["Thickness", show(d.thick)],
    ["Door size on the order", show(size(d.order_w, d.order_h))],
  ];
  if (size(d.cut_w, d.cut_h)) rows.push(["Finished cut size", size(d.cut_w, d.cut_h)]);
  rows.push(["Colour", show(d.colour)], ["Handle", show(d.handle_type)]);
  if (d.restile) rows.push(["Re-stile", "Yes"]);
  if (d.note) rows.push(["Door note", String(d.note)]);
  rows.push(
    ["Why", m.reason + (m.note ? `: ${m.note}` : "")],
    ["Reported by", show(m.reported_name)],
    ["When", when(m.reported_at)],
    ["Next booked install", m.install_at
      ? `${installWhen(m.install_at)}${m.install_truck ? ", " + m.install_truck : ""}. This door will not be ready unless it is remade before then.`
      : "No install booked yet"],
  );
  const subject = `Mis-cut, reorder required: Door ${show(m.opening)}${m.position ? " " + m.position : ""}, Job ${show(m.order_no)} ${show(m.client)}`;
  const tr = (k: string, v: string) =>
    `<tr><td style="padding:7px 14px 7px 0;color:#6E6E76;font-size:13px;vertical-align:top;white-space:nowrap">${esc(k)}</td>` +
    `<td style="padding:7px 0;font-size:15px;color:#17171A">${esc(v)}</td></tr>`;
  const html =
    `<div style="font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;max-width:620px;margin:0 auto">` +
      `<div style="border:3px solid #C80000;border-radius:6px;padding:22px 24px">` +
        `<h1 style="font-size:21px;margin:0 0 6px;color:#C80000">Mis-Cut: Reorder Required</h1>` +
        `<p style="margin:0 0 18px;color:#17171A;font-size:15px">A door was cut wrong on the Cutting screen. ` +
          `Please order a replacement and reschedule making it.</p>` +
        `<table style="border-collapse:collapse;width:100%">${rows.map(([k, v]) => tr(k, v)).join("")}</table>` +
      `</div>` +
      `<p style="color:#8E8E99;font-size:12px;margin:14px 2px 0">Sent by the GIDC Cutting screen. Replying changes nothing.</p>` +
    `</div>`;
  const text = ["MIS-CUT: REORDER REQUIRED", "",
    "A door was cut wrong on the Cutting screen. Please order a replacement and reschedule making it.", "",
    ...rows.map(([k, v]) => `${(k + ":").padEnd(24)}${v}`)].join("\n");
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
    if (!Number.isInteger(id) || id <= 0) return json({ error: "Which mis-cut?" }, 400);
    const asCaller = { apikey: anon, Authorization: auth, "Content-Type": "application/json" };

    const got = await call("read it", `${url}/rest/v1/cut_miscuts?select=*&id=eq.${id}&emailed_at=is.null&state=eq.open`,
      { headers: asCaller });
    if (!got.ok) return json({ error: "Could not read the mis-cut", detail: await got.text() }, 500);
    const rows = (await got.json()) as Miscut[];
    if (!rows.length) return json({ ok: true, sent: 0 });

    const from = Deno.env.get("MISCUT_ALERT_FROM") ?? Deno.env.get("ORDER_EMAIL_FROM") ?? "onboarding@resend.dev";
    const to = (Deno.env.get("MISCUT_ALERT_TO") ?? "ashley@grinyer.ca,andrew@grinyer.ca")
      .split(",").map((s) => s.trim()).filter(Boolean);
    const mail = emailFor(rows[0]);
    const r = await call("resend", "https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: `Bearer ${resendKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({ from, to, subject: mail.subject, html: mail.html, text: mail.text }),
    });
    if (!r.ok) {
      const why = (await r.text().catch(() => "")).slice(0, 300);
      return json({ error: `The mis-cut is saved but the email to ${to.join(" and ")} would not send. Tell them directly.`, detail: why }, 502);
    }
    await call("stamp it", `${url}/rest/v1/rpc/cut_miscut_emailed`,
      { method: "POST", headers: asCaller, body: JSON.stringify({ p_id: id, p_note: "to " + to.join(", ") }) }).catch(() => {});
    return json({ ok: true, sent: 1, to });
  } catch (e) {
    console.log("fell over: " + ((e as Error)?.message ?? e));
    return json({ error: (e as Error)?.message ?? "Something went wrong" }, 500);
  }
});
