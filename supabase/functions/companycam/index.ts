// Supabase Edge Function: companycam
//
// Measurement app 2.87, Andrew 8 December 2026, phase one of the CompanyCam
// link. The app never holds the CompanyCam token: it lives here, as the
// Supabase secret COMPANYCAM_TOKEN, and every call goes through this function.
//
// What it does, one "action" per call:
//   project  find or make the CompanyCam project for a measurement job.
//            Looks in companycam_projects first (one project per job, made
//            once). If there is none, it searches CompanyCam for a project at
//            the same street address, the same unit (2.89: condos share a
//            street) and the customer's whole name, and links that, so a job
//            never makes a duplicate. Anything less makes a new project. Otherwise it creates one
//            with the customer name, address, phone and email.
//   photo    one photo from the app's camera. It is put in the private
//            Storage bucket companycam-photos, CompanyCam is given a link to
//            it that expires in a day, and the photo is added to the job's
//            project with its description (for example "Opening 12 Master
//            Bedroom") and tags. The photo is credited to the rep: their
//            login email is sent as X-CompanyCam-User. If CompanyCam does not
//            know that email the photo still goes in, under the token's
//            owner, with "taken by <name>" added to the description.
//   users    administrators only: which team logins have no CompanyCam user
//            with the same email, so the photos cannot carry their name.
//
// It reads the job AS THE CALLER: a job they may not see is not there, and
// the customer details come from the saved job, never from the request.
// Roles are an allowlist: admin, user and sales.
//
// Deploy:  Supabase dashboard, Edge Functions, Deploy a new function, Via
//          Editor, named exactly companycam. Paste this in and deploy.
//          Leave "Verify JWT" on: only signed in people may call it.
//
// Secrets it reads (Edge Functions, Secrets):
//   COMPANYCAM_TOKEN   required, the CompanyCam access token
//   SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY are Supabase's own
//
// Needs sql/companycam.sql run first (the table and the Storage bucket).
//
// No imports, on purpose, like the other functions: plain HTTP with a
// deadline on every call.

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

const CC = "https://api.companycam.com/v2";
const BUCKET = "companycam-photos";
const DEADLINE_MS = 25000;
const PHOTO_ROLES = ["admin", "user", "sales"];
// 10 Dec 2026: a Measure Tech tick (profiles.measure_tech) also sends
// photos, from the Final Measure app (finalmeasure.gidc.ca), whatever the
// team role. It is a tick because some people sell AND measure.
const MAX_PHOTO_BYTES = 12 * 1024 * 1024;
const KEEP_DAYS = 3;          // Storage copies are only there for CompanyCam to fetch
const KINDS: Record<string, string> = {
  exterior: "Exterior", notable: "Notable", door: "Door", closet: "Closet",
};

async function call(what: string, url: string, init: RequestInit, ms = DEADLINE_MS) {
  const started = Date.now();
  const stop = new AbortController();
  const timer = setTimeout(() => stop.abort(), ms);
  try {
    const r = await fetch(url, { ...init, signal: stop.signal });
    console.log(`${what}: ${r.status} in ${Date.now() - started}ms`);
    return r;
  } catch (e) {
    const how = (e as Error)?.name === "AbortError"
      ? `gave up after ${ms}ms`
      : `failed: ${(e as Error)?.message ?? e}`;
    console.log(`${what}: ${how} (${Date.now() - started}ms)`);
    throw new Error(`${what} ${how}`);
  } finally {
    clearTimeout(timer);
  }
}

const EMAIL = /^[^\s@,;<>]+@[^\s@,;<>]+\.[^\s@,;<>]+$/;
const norm = (v: unknown) => String(v ?? "").toLowerCase().replace(/[^a-z0-9]+/g, "");
const clean = (v: unknown, n = 200) => String(v ?? "").replace(/[\u0000-\u001f]+/g, " ").replace(/\s+/g, " ").trim().slice(0, n);
/* "123 Main Street" and "123 Main St." are the same house */
const street = (v: unknown) => norm(String(v ?? "").toLowerCase()
  .replace(/\b(street|st)\b\.?/g, "st").replace(/\b(avenue|ave)\b\.?/g, "ave")
  .replace(/\b(road|rd)\b\.?/g, "rd").replace(/\b(drive|dr)\b\.?/g, "dr")
  .replace(/\b(crescent|cres)\b\.?/g, "cres").replace(/\b(court|crt|ct)\b\.?/g, "ct")
  .replace(/\b(boulevard|blvd)\b\.?/g, "blvd").replace(/\b(place|pl)\b\.?/g, "pl")
  .replace(/\b(lane|ln)\b\.?/g, "ln").replace(/\b(circle|cir)\b\.?/g, "cir"));

/* 2.89, Andrew 8 Dec: condos share a street address. The unit is taken out
   of the address (Unit 12, Suite 12, Apt 12, #12, 12-55 Main St, 12 55 Main St
   is not guessed) so two units in one building never look like one home. */
const UNIT = /\b(?:unit|suite|ste|apt|apartment|condo|ph|penthouse)\.?\s*#?\s*([a-z0-9]+)\b|#\s*([a-z0-9]+)\b/i;
function splitAddr(v: unknown): { unit: string; street: string } {
  let a = String(v ?? "").toLowerCase().trim(), unit = "";
  const m = UNIT.exec(a);
  if (m) { unit = m[1] || m[2] || ""; a = (a.slice(0, m.index) + " " + a.slice(m.index + m[0].length)); }
  const lead = /^\s*([a-z]?\d+[a-z]?)\s*[-\u2013/]\s*(\d+\s+\S.*)$/i.exec(a);   // 1203-55 Main St
  if (!unit && lead) { unit = lead[1]; a = lead[2]; }
  return { unit: norm(unit).replace(/^0+(?=\d)/, ""), street: street(a.replace(/^[\s,]+|[\s,]+$/g, "")) };
}
/* every part of the customer's name must be in the project's name, as whole words */
const nameWords = (v: unknown) => String(v ?? "").toLowerCase().split(/[^a-z0-9']+/).map((w) => w.replace(/'/g, "")).filter((w) => w.length >= 2);
const sameName = (customer: string, project: unknown) => {
  const want = nameWords(customer), have = new Set(nameWords(project));
  return want.length > 0 && want.every((w) => have.has(w));
};

type Job = { customer?: string; address?: string; city?: string; phone?: string; email?: string };

/* 2.97: the GPS position written into the photo itself (EXIF), the way a
   phone camera does, so CompanyCam reads it from the file as well as from
   the coordinates sent beside it. A small EXIF block: IFD0 with only the GPS
   pointer, then latitude and longitude as degrees, minutes, seconds. */
export function withGps(jpg: Uint8Array, lat: number, lon: number): Uint8Array {
  if (jpg[0] !== 0xff || jpg[1] !== 0xd8) return jpg;
  const t = new Uint8Array(140), v = new DataView(t.buffer);
  t.set([0x49, 0x49]); v.setUint16(2, 42, true); v.setUint32(4, 8, true);
  v.setUint16(8, 1, true);                                         // IFD0: one entry
  v.setUint16(10, 0x8825, true); v.setUint16(12, 4, true); v.setUint32(14, 1, true); v.setUint32(18, 26, true);
  v.setUint32(22, 0, true);
  v.setUint16(26, 5, true);                                        // GPS IFD: five entries
  const entry = (i: number, tag: number, type: number, count: number, val: (o: number) => void) => {
    const o = 28 + i * 12; v.setUint16(o, tag, true); v.setUint16(o + 2, type, true); v.setUint32(o + 4, count, true); val(o + 8);
  };
  entry(0, 0x0000, 1, 4, (o) => t.set([2, 3, 0, 0], o));
  entry(1, 0x0001, 2, 2, (o) => t.set([lat < 0 ? 0x53 : 0x4e, 0], o));
  entry(2, 0x0002, 5, 3, (o) => v.setUint32(o, 92, true));
  entry(3, 0x0003, 2, 2, (o) => t.set([lon < 0 ? 0x57 : 0x45, 0], o));
  entry(4, 0x0004, 5, 3, (o) => v.setUint32(o, 116, true));
  v.setUint32(88, 0, true);
  const dms = (at: number, x: number) => {
    x = Math.abs(x); const d = Math.floor(x), m = Math.floor((x - d) * 60), s = Math.round(((x - d) * 60 - m) * 60 * 10000);
    [[d, 1], [m, 1], [s, 10000]].forEach(([n, q], i) => { v.setUint32(at + i * 8, n, true); v.setUint32(at + i * 8 + 4, q, true); });
  };
  dms(92, lat); dms(116, lon);
  const head = [0xff, 0xe1, 0, 0, 0x45, 0x78, 0x69, 0x66, 0, 0];   // APP1 "Exif\0\0"
  const len = 2 + 6 + t.length; head[2] = len >> 8; head[3] = len & 255;
  const out = new Uint8Array(2 + head.length + t.length + jpg.length - 2);
  out.set([0xff, 0xd8]); out.set(head, 2); out.set(t, 2 + head.length); out.set(jpg.subarray(2), 2 + head.length + t.length);
  return out;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  try {
    const url = Deno.env.get("SUPABASE_URL") ?? "";
    const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const token = Deno.env.get("COMPANYCAM_TOKEN") ?? "";
    if (!url || !anon || !service)
      return json({ error: "This function cannot see the Supabase keys. Deploy it again." }, 500);
    if (!token)
      return json({ error: "CompanyCam is not set up yet. Add COMPANYCAM_TOKEN in Supabase.", setup: true }, 400);

    const auth = req.headers.get("Authorization") ?? "";
    if (!auth) return json({ error: "Not signed in" }, 401);
    const asCaller = { apikey: anon, Authorization: auth };
    const asService = { apikey: service, Authorization: `Bearer ${service}` };
    const ccHead = (who?: string) => ({
      Authorization: `Bearer ${token}`, Accept: "application/json", "Content-Type": "application/json",
      ...(who ? { "X-CompanyCam-User": who } : {}),
    });

    let body: Record<string, unknown>;
    try { body = await req.json(); } catch { return json({ error: "Bad request" }, 400); }
    const action = String(body.action ?? "");

    // who is calling, and may they (roles are an allowlist)
    const me = await call("who is calling", `${url}/auth/v1/user`, { headers: asCaller });
    const user = me.ok ? await me.json().catch(() => null) : null;
    if (!user?.id) return json({ error: "Not signed in" }, 401);
    let pr = await call("their role",
      `${url}/rest/v1/profiles?select=name,role,measure_tech&id=eq.${encodeURIComponent(user.id)}`,
      { headers: asCaller });
    if (pr.status === 400)   // final-measure.sql not run yet: no tick column
      pr = await call("their role",
        `${url}/rest/v1/profiles?select=name,role&id=eq.${encodeURIComponent(user.id)}`,
        { headers: asCaller });
    const prof = (pr.ok ? await pr.json().catch(() => []) : [])[0] ?? {};
    const role = String(prof.role ?? "");
    if (!PHOTO_ROLES.includes(role) && prof.measure_tech !== true)
      return json({ error: "Your login cannot send photos to CompanyCam" }, 403);
    const myEmail = String(user.email ?? "").trim().toLowerCase();
    const myName = clean(prof.name || myEmail, 80);

    // ---- users: administrators only ----
    if (action === "users") {
      if (role !== "admin") return json({ error: "Administrators only" }, 403);
      const cc: { email_address?: string; first_name?: string; last_name?: string }[] = [];
      for (let page = 1; page <= 10; page++) {
        const r = await call(`companycam users ${page}`, `${CC}/users?per_page=100&page=${page}`, { headers: ccHead() });
        if (!r.ok) return json({ error: `CompanyCam said ${r.status} when asked for its users. Check the token.` }, 502);
        const rows = await r.json().catch(() => []);
        if (!Array.isArray(rows) || !rows.length) break;
        cc.push(...rows);
        if (rows.length < 100) break;
      }
      const have = new Set(cc.map((u) => String(u.email_address ?? "").toLowerCase()).filter(Boolean));
      const pf = await call("team profiles", `${url}/rest/v1/profiles?select=id,name,role&role=in.(admin,user,sales)`, { headers: asService });
      const team: { id: string; name?: string; role?: string }[] = pf.ok ? await pf.json().catch(() => []) : [];
      const emails = new Map<string, string>();
      for (let page = 1; page <= 10; page++) {
        const r = await call(`logins ${page}`, `${url}/auth/v1/admin/users?per_page=200&page=${page}`, { headers: asService });
        if (!r.ok) break;
        const got = await r.json().catch(() => ({}));
        const list = Array.isArray(got?.users) ? got.users : [];
        list.forEach((u: { id: string; email?: string }) => emails.set(u.id, String(u.email ?? "").toLowerCase()));
        if (list.length < 200) break;
      }
      const rows = team.map((t) => {
        const email = emails.get(t.id) ?? "";
        return { name: t.name ?? "", role: t.role ?? "", email, inCompanyCam: !!email && have.has(email) };
      }).sort((a, b) => Number(a.inCompanyCam) - Number(b.inCompanyCam) || a.name.localeCompare(b.name));
      return json({ ok: true, companycamUsers: cc.length, team: rows });
    }

    if (action !== "project" && action !== "photo") return json({ error: "Unknown action" }, 400);

    // ---- the job, read as the caller ----
    const id = String(body.job ?? "").trim();
    if (!id) return json({ error: "Which job?" }, 400);
    const got = await call("read the job",
      `${url}/rest/v1/jobs?select=id,customer,data&id=eq.${encodeURIComponent(id)}`, { headers: asCaller });
    const rows = got.ok ? await got.json().catch(() => []) : [];
    if (!got.ok || !rows.length)
      return json({ error: "That job is not saved online yet", retry: true }, 404);
    const job = (rows[0].data ?? {}) as Job;
    const customer = clean(job.customer || rows[0].customer, 120);
    if (!customer) return json({ error: "Put the customer name in first", retry: true }, 409);

    // ---- find or make the project ----
    const linkRow = await call("our link", `${url}/rest/v1/companycam_projects?select=project_id,project_url&job_id=eq.${encodeURIComponent(id)}`,
      { headers: asService });
    if (!linkRow.ok)
      return json({ error: "The CompanyCam table is missing. Run companycam.sql in Supabase." }, 500);
    let link = ((await linkRow.json().catch(() => [])) as { project_id: string; project_url?: string }[])[0];
    let how = "already linked";

    if (!link) {
      const addr = clean(job.address, 120), city = clean(job.city, 60);
      let found: { id: string; project_url?: string; name?: string } | undefined;
      if (addr) {
        // 2.89: link only when the street, the unit (none on both, or the same) and the whole name all match
        const mine = splitAddr(addr);
        const q = String(addr).replace(UNIT, " ").replace(/^\s*[a-z]?\d+[a-z]?\s*[-\u2013/]\s*(?=\d)/i, "").replace(/\s+/g, " ").replace(/^[\s,]+|[\s,]+$/g, "").trim();
        const s = await call("search companycam", `${CC}/projects?per_page=50&query=${encodeURIComponent(q || addr)}`, { headers: ccHead() });
        const list = s.ok ? await s.json().catch(() => []) : [];
        found = (Array.isArray(list) ? list : []).find((p: { name?: string; address?: { street_address_1?: string; street_address_2?: string; city?: string } }) => {
          const theirs = splitAddr(`${p.address?.street_address_1 ?? ""} ${p.address?.street_address_2 ?? ""}`);
          return !!mine.street && theirs.street === mine.street && theirs.unit === mine.unit &&
            (!city || !p.address?.city || norm(p.address.city) === norm(city)) &&
            sameName(customer, p.name);
        });
      }
      if (found) {
        how = "linked to the project already in CompanyCam";
      } else {
        const project: Record<string, unknown> = { name: customer };
        if (addr || city)
          project.address = { street_address_1: addr, city, state: "ON", country: "CA" };
        const contact: Record<string, string> = { name: customer };
        if (EMAIL.test(String(job.email ?? "").trim())) contact.email = String(job.email).trim();
        if (clean(job.phone, 40)) contact.phone_number = clean(job.phone, 40);
        project.primary_contact = contact;
        const send = (who?: string) => call("create project", `${CC}/projects`,
          { method: "POST", headers: ccHead(who), body: JSON.stringify({ project }) });
        let c = await send(EMAIL.test(myEmail) ? myEmail : undefined);
        if (!c.ok && c.status >= 400 && c.status < 500 && c.status !== 401) c = await send();
        if (!c.ok) {
          const said = await c.text().catch(() => "");
          console.log("companycam refused the project: " + said.slice(0, 400));
          return json({ error: c.status === 401 ? "CompanyCam did not accept the token" : `CompanyCam would not make the project (${c.status})`, retry: c.status >= 500 }, 502);
        }
        found = await c.json().catch(() => undefined);
        if (!found?.id) return json({ error: "CompanyCam made no project", retry: true }, 502);
        how = "created";
      }
      const pid = String(found.id);
      const purl = String(found.project_url ?? `https://app.companycam.com/projects/${pid}`);
      // first one in wins, so two phones at once still give one project per job
      await call("save our link", `${url}/rest/v1/companycam_projects?on_conflict=job_id`, {
        method: "POST",
        headers: { ...asService, "Content-Type": "application/json", Prefer: "resolution=ignore-duplicates" },
        body: JSON.stringify({ job_id: id, project_id: pid, project_url: purl, how, made_by: user.id }),
      });
      const again = await call("read our link", `${url}/rest/v1/companycam_projects?select=project_id,project_url&job_id=eq.${encodeURIComponent(id)}`,
        { headers: asService });
      link = ((again.ok ? await again.json().catch(() => []) : []) as typeof link[])[0] ?? { project_id: pid, project_url: purl };
    }

    if (action === "project")
      return json({ ok: true, project: link.project_id, url: link.project_url, how });

    // ---- photo ----
    const kind = String(body.kind ?? "");
    if (!KINDS[kind]) return json({ error: "What kind of photo?" }, 400);
    const label = clean(body.label, 120);
    if ((kind === "door" || kind === "closet") && !/\d/.test(label))
      return json({ error: "A door or closet photo needs its number" }, 400);
    const note = clean(body.note, 300);
    const img = String(body.image ?? "").replace(/^data:image\/\w+;base64,/, "").replace(/\s+/g, "");
    if (!img || !/^[A-Za-z0-9+/]+=*$/.test(img)) return json({ error: "The photo did not come through" }, 400);
    if (img.length * 0.75 > MAX_PHOTO_BYTES) return json({ error: "The photo is too large" }, 413);
    let bytes = Uint8Array.from(atob(img), (c) => c.charCodeAt(0));
    if (bytes[0] !== 0xff || bytes[1] !== 0xd8) return json({ error: "That is not a JPEG photo" }, 400);
    /* 2.96, Andrew 9 Dec: the phone's GPS position where the photo was taken,
       so it sits on the CompanyCam map like a photo from its own camera.
       2.97: also written into the photo file (EXIF), since CompanyCam showed no pin. */
    const lat = Number(body.lat), lon = Number(body.lon);
    let coordinates: { lat: number; lon: number } | undefined =
      body.lat != null && body.lon != null && isFinite(lat) && isFinite(lon) && Math.abs(lat) <= 90 && Math.abs(lon) <= 180 && (lat || lon)
        ? { lat, lon } : undefined;
    if (coordinates) bytes = withGps(bytes, lat, lon);

    const day = new Date().toISOString().slice(0, 10);
    const path = `${day}/${id.replace(/[^\w-]/g, "")}-${crypto.randomUUID()}.jpg`;
    const up = await call("store the photo", `${url}/storage/v1/object/${BUCKET}/${path}`, {
      method: "POST", headers: { ...asService, "Content-Type": "image/jpeg", "x-upsert": "false" }, body: bytes,
    });
    if (!up.ok) {
      console.log("storage said: " + (await up.text().catch(() => "")).slice(0, 300));
      return json({ error: "The photo could not be stored. Run companycam.sql in Supabase.", retry: true }, 500);
    }
    const sg = await call("link for companycam", `${url}/storage/v1/object/sign/${BUCKET}/${path}`, {
      method: "POST", headers: { ...asService, "Content-Type": "application/json" }, body: JSON.stringify({ expiresIn: 86400 }),
    });
    const signed = sg.ok ? (await sg.json().catch(() => ({})))?.signedURL : "";
    if (!signed) return json({ error: "The photo link could not be made", retry: true }, 500);
    const uri = `${url}/storage/v1${String(signed).startsWith("/") ? "" : "/"}${signed}`;

    const at = Number(body.taken) > 0 ? Math.floor(Number(body.taken) / 1000) : Math.floor(Date.now() / 1000);
    const base = [label || KINDS[kind], note].filter(Boolean).join(", ");
    const tags = [KINDS[kind], ...(kind === "door" || kind === "closet" ? [label.split(" ").slice(0, 2).join(" ")] : []), "Measurement app"];
    const post = (who: string | undefined, description: string) => call("add the photo", `${CC}/projects/${encodeURIComponent(link.project_id)}/photos`, {
      method: "POST", headers: ccHead(who),
      body: JSON.stringify({ photo: { uri, captured_at: at, description, tags, ...(coordinates ? { coordinates } : {}) } }),
    });
    let p = await post(EMAIL.test(myEmail) ? myEmail : undefined, base);
    if (!p.ok && coordinates && (p.status === 400 || p.status === 422)) {   // never lose a photo over its position
      console.log("with the position: " + (await p.text().catch(() => "")).slice(0, 300));
      coordinates = undefined;
      p = await post(EMAIL.test(myEmail) ? myEmail : undefined, base);
    }
    let credited = true;
    if (!p.ok && p.status >= 400 && p.status < 500 && p.status !== 401 && p.status !== 404) {
      console.log("with the rep's email: " + (await p.text().catch(() => "")).slice(0, 300));
      credited = false;
      p = await post(undefined, `${base} (taken by ${myName})`);
    }
    if (!p.ok) {
      const said = await p.text().catch(() => "");
      console.log("companycam refused the photo: " + said.slice(0, 400));
      if (p.status === 404) {   // the project was deleted in CompanyCam: forget it, the next try makes a new one
        await call("forget the link", `${url}/rest/v1/companycam_projects?job_id=eq.${encodeURIComponent(id)}`,
          { method: "DELETE", headers: asService });
      }
      return json({ error: `CompanyCam would not take the photo (${p.status})`, retry: p.status >= 500 || p.status === 404 || p.status === 429 }, 502);
    }
    const photo = await p.json().catch(() => ({}));
    console.log("photo " + (photo?.id ?? "?") + " sent with position " + JSON.stringify(coordinates ?? null) + ", CompanyCam has " + JSON.stringify(photo?.coordinates ?? null));

    // tidy: Storage copies older than KEEP_DAYS, a day folder at a time. Never fails the photo.
    try {
      const ls = await call("old photo days", `${url}/storage/v1/object/list/${BUCKET}`, {
        method: "POST", headers: { ...asService, "Content-Type": "application/json" },
        body: JSON.stringify({ prefix: "", limit: 100, sortBy: { column: "name", order: "asc" } }),
      });
      const days = ls.ok ? await ls.json().catch(() => []) : [];
      const cut = new Date(Date.now() - KEEP_DAYS * 86400000).toISOString().slice(0, 10);
      const old = (Array.isArray(days) ? days : []).map((d: { name?: string }) => String(d.name ?? ""))
        .filter((n) => /^\d{4}-\d\d-\d\d$/.test(n) && n < cut).slice(0, 2);
      for (const d of old) {
        const inside = await call(`photos of ${d}`, `${url}/storage/v1/object/list/${BUCKET}`, {
          method: "POST", headers: { ...asService, "Content-Type": "application/json" },
          body: JSON.stringify({ prefix: d, limit: 1000 }),
        });
        const files = inside.ok ? await inside.json().catch(() => []) : [];
        const prefixes = (Array.isArray(files) ? files : []).map((f: { name?: string }) => `${d}/${f.name}`);
        if (prefixes.length)
          await call(`remove ${d}`, `${url}/storage/v1/object/${BUCKET}`, {
            method: "DELETE", headers: { ...asService, "Content-Type": "application/json" }, body: JSON.stringify({ prefixes }),
          });
      }
    } catch (_) { /* next photo tries again */ }

    return json({ ok: true, project: link.project_id, url: link.project_url, located: !!coordinates, ccCoords: photo?.coordinates ?? null, photo: photo?.id ?? null, credited, how });
  } catch (e) {
    console.log("failed: " + ((e as Error)?.message ?? e));
    return json({ error: "Could not reach CompanyCam just now", retry: true }, 502);
  }
});
