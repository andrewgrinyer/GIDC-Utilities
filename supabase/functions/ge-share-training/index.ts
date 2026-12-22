// Supabase Edge Function: ge-share-training
//
// Grinyer Environmental, Andrew, 1 December 2026: "Share my training",
// and (same day) Share by email for a library document or a submitted form.
// Emails ONE PDF of a person's safety training (WHMIS, Working at
// Heights, Confined Space, Four or Five Step) to an address typed in on
// the Grinyer Environmental page. The PDF starts with a summary page
// (each course, completed and expiry dates), then every certificate kept
// for that person: PDF pages as they are, photos one to a page.
//
// It reads everything AS THE CALLER, never as an administrator: the
// records through the database and the files through storage, with the
// caller's own sign in. So it can only ever send what that login may see
// on the page, which is nothing unless can_use_ge() says yes. It needs
// no service role key at all. Each share is logged in ge_training_shares.
//
// Deploy:  Supabase dashboard, Edge Functions, Deploy a new function, Via
//          Editor, named exactly ge-share-training. Paste this in and deploy.
//
// Secrets it reads, set under Edge Functions, Secrets:
//   RESEND_API_KEY   required. Already set: the order emails use it.
//   GE_EMAIL_FROM    optional, the address it sends from; falls back to
//                    ORDER_EMAIL_FROM, then Resend's test address
//
// The only import is pdf-lib, loaded inside the request rather than at
// the top, so that if it ever fails to load the page gets a sentence
// saying so instead of the function hanging on startup.

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json" },
  });

const COURSES: [string, string][] = [
  ["whmis", "WHMIS"],
  ["heights", "Working at Heights"],
  ["confined", "Confined Space"],
  ["steps", "Four or Five Step"],
];
const LIMIT_BYTES = 30 * 1024 * 1024; // Resend takes up to 40 MB once encoded

async function call(what: string, url: string, init: RequestInit, ms = 25000) {
  const started = Date.now();
  const stop = new AbortController();
  const timer = setTimeout(() => stop.abort(), ms);
  try {
    const r = await fetch(url, { ...init, signal: stop.signal });
    console.log(`${what}: ${r.status} in ${Date.now() - started}ms`);
    return r;
  } catch (e) {
    const how = (e as Error)?.name === "AbortError"
      ? `gave up after ${ms}ms` : `failed: ${(e as Error)?.message ?? e}`;
    console.log(`${what}: ${how}`);
    throw new Error(`${what} ${how}`);
  } finally {
    clearTimeout(timer);
  }
}

type Cert = {
  id: string; person: string; course: string; file_name: string; path: string;
  content_type: string | null; completed_on: string | null; expires_on: string | null;
};

function nice(d: string | null) {
  if (!d) return "";
  const t = new Date(d + "T12:00:00Z");
  return t.toLocaleDateString("en-CA", { year: "numeric", month: "long", day: "numeric", timeZone: "UTC" });
}
function esc(s: string) {
  return s.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]!));
}
// Helvetica in a PDF knows only the Western European letters.
function plain(s: string) {
  return String(s ?? "").normalize("NFKD").replace(/[^\x20-\x7E\xA0-\xFF]/g, "");
}
function b64(bytes: Uint8Array) {
  let s = "";
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(s);
}

// Andrew, 1 December: share one library document (CB Shield or
// Hydroguard), or one submitted form's picture, by email. Read as the
// caller like the training, so only what that login may see goes out.
async function shareOne(kind: string, id: string, email: string,
                        c: { url: string; asCaller: Record<string, string>; resendKey: string; from: string }) {
  if (!/^[0-9a-f-]{36}$/i.test(id)) return json({ error: "Which one?" }, 400);
  const table = kind === "document" ? "ge_documents" : "ge_form_submissions";
  const got = await call(`read the ${kind}`, `${c.url}/rest/v1/${table}?select=*&id=eq.${id}`, { headers: c.asCaller });
  const rows = got.ok ? await got.json().catch(() => []) : [];
  if (!rows.length) return json({ error: "That is not there, or is not yours to send" }, 404);
  const r = rows[0];
  let bucket: string, path: string, fileName: string, subject: string, html: string, text: string;
  if (kind === "document") {
    const folder = r.folder === "cb_shield" ? "CB Shield" : "Hydroguard";
    bucket = "ge-documents"; path = r.path; fileName = r.file_name;
    subject = `${r.title}, ${folder}, Grinyer Environmental`;
    text = `Attached is ${r.title} (${folder}) from Grinyer Environmental.`;
    html = `<p>Attached is <b>${esc(r.title)}</b> (${esc(folder)}) from Grinyer Environmental.</p><p>Grinyer Environmental, Stormwater Services</p>`;
  } else {
    if (!r.photo_path) return json({ error: "That form has no picture to send" }, 404);
    const name = r.form_type === "csp" ? "Confined Space Entry Permit" : "Daily Hazard Assessment";
    const bits = [r.site, r.form_date ? nice(r.form_date) : ""].filter(Boolean).join(", ");
    bucket = "ge-form-photos"; path = r.photo_path;
    fileName = `${name} ${r.form_date ?? ""} ${String(r.site ?? "").replace(/[^\w ]+/g, "")}`.replace(/\s+/g, " ").trim() + ".png";
    subject = `${name}${bits ? ", " + bits : ""}, Grinyer Environmental`;
    text = `Attached is the ${name}${bits ? " for " + bits : ""}, as submitted by ${r.submitted_by_name ?? "the crew"}.`;
    html = `<p>Attached is the <b>${esc(name)}</b>${bits ? " for " + esc(bits) : ""}, as submitted by ${esc(r.submitted_by_name ?? "the crew")}.</p><p>Grinyer Environmental, Stormwater Services</p>`;
  }
  const f = await call("fetch the file",
    `${c.url}/storage/v1/object/authenticated/${bucket}/${path.split("/").map(encodeURIComponent).join("/")}`,
    { headers: c.asCaller });
  if (!f.ok) return json({ error: "The file could not be read, so nothing was sent" }, 404);
  const bytes = new Uint8Array(await f.arrayBuffer());
  if (bytes.length > LIMIT_BYTES) return json({ error: "That file is too large to email. Send a download link instead." }, 413);
  const sent = await call("resend", "https://api.resend.com/emails", {
    method: "POST",
    headers: { Authorization: `Bearer ${c.resendKey}`, "Content-Type": "application/json" },
    body: JSON.stringify({ from: c.from, to: [email], subject, html, text,
                           attachments: [{ filename: fileName, content: b64(bytes) }] }),
  }, 45000);
  if (!sent.ok) {
    console.log("resend refused it: " + (await sent.text().catch(() => "")).slice(0, 400));
    return json({ error: "The email would not send. Try again in a minute." }, 502);
  }
  await call("log the share", `${c.url}/rest/v1/ge_email_shares`, {
    method: "POST", headers: { ...c.asCaller, "Content-Type": "application/json", Prefer: "return=minimal" },
    body: JSON.stringify({ kind, ref: id, title: kind === "document" ? r.title : subject, email }),
  }).catch(() => {});
  return json({ ok: true, files: 1 });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL") ?? "";
    const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    const resendKey = Deno.env.get("RESEND_API_KEY") ?? "";
    if (!url || !anon)
      return json({ error: "This function cannot see SUPABASE_URL or SUPABASE_ANON_KEY. Deploy it again." }, 500);
    if (!resendKey)
      return json({ error: "No sending account is set up yet. Add RESEND_API_KEY in Supabase." }, 400);

    const auth = req.headers.get("Authorization") ?? "";
    if (!auth) return json({ error: "Not signed in" }, 401);
    const asCaller = { apikey: anon, Authorization: auth };

    let body: { person?: string; email?: string; kind?: string; id?: string };
    try { body = await req.json(); } catch { return json({ error: "Bad request" }, 400); }
    const person = String(body.person ?? "").trim();
    const email = String(body.email ?? "").trim();
    const kind = String(body.kind ?? "training");
    if (kind === "training" && !person) return json({ error: "Whose training?" }, 400);
    if (!/^[^\s@,;<>]+@[^\s@,;<>]+\.[^\s@,;<>]+$/.test(email))
      return json({ error: "That email address does not look right" }, 400);

    const ok = await call("can_use_ge", `${url}/rest/v1/rpc/can_use_ge`,
      { method: "POST", headers: { ...asCaller, "Content-Type": "application/json" }, body: "{}" });
    if (!ok.ok || (await ok.json().catch(() => false)) !== true)
      return json({ error: "Grinyer Environmental is not open to this login" }, 403);

    const from = Deno.env.get("GE_EMAIL_FROM") ?? Deno.env.get("ORDER_EMAIL_FROM") ?? "onboarding@resend.dev";
    if (kind === "document" || kind === "form")
      return await shareOne(kind, String(body.id ?? ""), email, { url, asCaller, resendKey, from });

    const got = await call("read the training",
      `${url}/rest/v1/ge_training?select=*&person=eq.${encodeURIComponent(person)}&order=course.asc,completed_on.desc.nullslast`,
      { headers: asCaller });
    const certs: Cert[] = got.ok ? await got.json().catch(() => []) : [];
    if (!certs.length) return json({ error: `There is no training on file for ${person} yet` }, 404);

    let PDF: typeof import("npm:pdf-lib@1.17.1");
    try { PDF = await import("npm:pdf-lib@1.17.1"); }
    catch (e) {
      console.log("pdf-lib would not load: " + (e as Error)?.message);
      return json({ error: "The PDF maker would not load. Try again in a minute." }, 503);
    }
    const { PDFDocument, StandardFonts, rgb } = PDF;
    const out = await PDFDocument.create();
    out.setTitle(`Training records, ${plain(person)}`);
    out.setAuthor("Grinyer Environmental");
    const font = await out.embedFont(StandardFonts.Helvetica);
    const bold = await out.embedFont(StandardFonts.HelveticaBold);
    const blue = rgb(10 / 255, 88 / 255, 192 / 255), sky = rgb(84 / 255, 195 / 255, 239 / 255);
    const ink = rgb(16 / 255, 38 / 255, 60 / 255), grey = rgb(91 / 255, 116 / 255, 135 / 255);

    // The summary page, US letter.
    const cover = out.addPage([612, 792]);
    cover.drawText("GRINYER ENVIRONMENTAL", { x: 54, y: 730, size: 18, font: bold, color: sky });
    cover.drawText("STORMWATER SERVICES", { x: 54, y: 712, size: 9, font: bold, color: blue });
    cover.drawRectangle({ x: 54, y: 698, width: 504, height: 4, color: sky });
    cover.drawRectangle({ x: 54, y: 693, width: 504, height: 1.5, color: blue });
    cover.drawText("Safety training records", { x: 54, y: 656, size: 22, font: bold, color: ink });
    cover.drawText(plain(person), { x: 54, y: 628, size: 16, font, color: ink });
    const today = new Date().toLocaleDateString("en-CA", { year: "numeric", month: "long", day: "numeric", timeZone: "America/Toronto" });
    cover.drawText(`Prepared ${today}`, { x: 54, y: 608, size: 10, font, color: grey });
    let y = 566;
    for (const [key, label] of COURSES) {
      const mine = certs.filter((c) => c.course === key);
      cover.drawText(label, { x: 54, y, size: 13, font: bold, color: blue });
      y -= 18;
      if (!mine.length) {
        cover.drawText("Nothing on file", { x: 66, y, size: 11, font, color: grey });
        y -= 26;
        continue;
      }
      for (const c of mine) {
        const bits = [c.completed_on ? `Completed ${nice(c.completed_on)}` : "",
                      c.expires_on ? `Expires ${nice(c.expires_on)}` : ""].filter(Boolean).join("   ");
        cover.drawText(plain(c.file_name).slice(0, 80), { x: 66, y, size: 11, font, color: ink });
        if (bits) { y -= 14; cover.drawText(bits, { x: 66, y, size: 10, font, color: grey }); }
        y -= 20;
        if (y < 80) break;
      }
      y -= 8;
    }

    let total = 0, added = 0;
    const skipped: string[] = [];
    for (const [key] of COURSES) {
      for (const c of certs.filter((x) => x.course === key)) {
        const f = await call(`fetch ${c.path}`,
          `${url}/storage/v1/object/authenticated/ge-training/${c.path.split("/").map(encodeURIComponent).join("/")}`,
          { headers: asCaller });
        if (!f.ok) { skipped.push(c.file_name); continue; }
        const bytes = new Uint8Array(await f.arrayBuffer());
        total += bytes.length;
        if (total > LIMIT_BYTES) { skipped.push(c.file_name + " (too large to email)"); continue; }
        const type = (c.content_type || f.headers.get("content-type") || "").toLowerCase();
        try {
          if (type.includes("pdf") || /\.pdf$/i.test(c.file_name)) {
            const src = await PDFDocument.load(bytes, { ignoreEncryption: true });
            const pages = await out.copyPages(src, src.getPageIndices());
            pages.forEach((p) => out.addPage(p));
          } else {
            const img = type.includes("png") ? await out.embedPng(bytes) : await out.embedJpg(bytes);
            const page = out.addPage([612, 792]);
            const s = Math.min(540 / img.width, 720 / img.height, 1.5);
            const w = img.width * s, h = img.height * s;
            page.drawImage(img, { x: (612 - w) / 2, y: (792 - h) / 2, width: w, height: h });
          }
          added++;
        } catch (e) {
          console.log(`could not add ${c.file_name}: ${(e as Error)?.message}`);
          skipped.push(c.file_name);
        }
      }
    }
    if (!added) return json({ error: "None of the certificates could be read, so nothing was sent" }, 422);
    const pdf = await out.save();

    const subject = `Training records: ${person}, Grinyer Environmental`;
    const list = COURSES.map(([key, label]) => {
      const mine = certs.filter((c) => c.course === key);
      const when = mine.map((c) => c.expires_on ? `expires ${nice(c.expires_on)}` : c.completed_on ? `completed ${nice(c.completed_on)}` : "on file");
      return `<li><b>${esc(label)}</b>: ${mine.length ? esc(when.join(", ")) : "nothing on file"}</li>`;
    }).join("");
    const html = `<p>Attached are the safety training records for <b>${esc(person)}</b> of Grinyer Environmental.</p>` +
      `<ul>${list}</ul><p>Grinyer Environmental, Stormwater Services</p>`;
    const text = `Attached are the safety training records for ${person} of Grinyer Environmental.\n\n` +
      COURSES.map(([key, label]) => `${label}: ${certs.some((c) => c.course === key) ? "on file" : "nothing on file"}`).join("\n");
    const fileName = `Training records ${person.replace(/[^\w ]+/g, "")}.pdf`;

    const sent = await call("resend", "https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: `Bearer ${resendKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({ from, to: [email], subject, html, text,
                             attachments: [{ filename: fileName, content: b64(pdf) }] }),
    }, 45000);
    if (!sent.ok) {
      const said = await sent.text().catch(() => "");
      console.log("resend refused it: " + said.slice(0, 400));
      return json({ error: "The email would not send. Try again, or download the certificates instead." }, 502);
    }

    await call("log the share", `${url}/rest/v1/ge_training_shares`, {
      method: "POST",
      headers: { ...asCaller, "Content-Type": "application/json", Prefer: "return=minimal" },
      body: JSON.stringify({ person, email, files: added }),
    }).catch(() => { /* the email went, which is what matters */ });

    return json({ ok: true, files: added, skipped });
  } catch (e) {
    console.log("fell over: " + ((e as Error)?.message ?? e));
    return json({ error: (e as Error)?.message ?? "Something went wrong" }, 500);
  }
});
