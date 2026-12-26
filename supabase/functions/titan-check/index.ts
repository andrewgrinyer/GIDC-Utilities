// Supabase Edge Function: titan-check
//
// Titan GPS connection check (Andrew 23 Dec 2026: "let's link titan API
// next"). ONE read of Titan's Current Locations (GET /api/v2/current-locations,
// headers "Authorization: Access-Key <key>" and "Token: <token>", from the
// Titan API Developer Docs). It never writes to Titan and sends no email.
//
// What each Titan unit is called, its unit number, last position and
// odometer go into public.titan_check (sql/titan-check.sql), which no web
// page can read. The answer to the caller is only "worked or not" and how
// many units, so this function shows nobody where the trucks are.
// At most one Titan call a minute (Titan allows one per 15 seconds).
//
// Deploy: named exactly titan-check. Secrets: TITAN_ACCESS_KEY, TITAN_TOKEN,
// optional TITAN_API_URL.

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, GET, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

async function call(url: string, init: RequestInit, ms = 20000) {
  const stop = new AbortController();
  const t = setTimeout(() => stop.abort(), ms);
  try { return await fetch(url, { ...init, signal: stop.signal }); } finally { clearTimeout(t); }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  try {
    const url = Deno.env.get("SUPABASE_URL") ?? "";
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const key = (Deno.env.get("TITAN_ACCESS_KEY") ?? "").trim(), tok = (Deno.env.get("TITAN_TOKEN") ?? "").trim();
    const api = Deno.env.get("TITAN_API_URL") || "https://secure.certifiedtrackingsolutions.ca/api/v2/current-locations";
    if (!url || !service) return json({ error: "This function cannot see its own environment." }, 500);
    if (!key || !tok) return json({ ok: false, error: "TITAN_ACCESS_KEY and TITAN_TOKEN are not both set" }, 400);
    const db = { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "application/json" };

    // Security review 25 Dec 2026: only the server side (the install Action's
    // service key) or a Grinyer administrator may run this check; each run
    // spends paid Google Maps calls.
    {
      const auth = req.headers.get("Authorization") ?? "";
      let claim: { role?: string } = {};
      try { claim = JSON.parse(atob((auth.split(" ")[1] || "").split(".")[1].replace(/-/g, "+").replace(/_/g, "/"))); } catch { /* not a JWT */ }
      const server = auth === `Bearer ${service}` || claim.role === "service_role";
      if (!server) {
        const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
        const a = auth ? await call(`${url}/rest/v1/rpc/is_admin`, { method: "POST",
          headers: { apikey: anon || service, Authorization: auth, "Content-Type": "application/json" }, body: "{}" }).catch(() => null) : null;
        if (!a || !a.ok || (await a.json().catch(() => false)) !== true) return json({ error: "Administrators only" }, 403);
      }
    }

    // Google route check (23 Dec): shop to the first install of today, now
    // and at its booked start. Answers minutes only, never the address.
    let body: Record<string, unknown> = {};
    try { body = await req.json(); } catch { /* none */ }
    if (body.route === true) {
      const gkey = Deno.env.get("GOOGLE_MAPS_KEY") ?? "";
      if (!gkey) return json({ ok: false, error: "GOOGLE_MAPS_KEY is not set" }, 400);
      const shop = Deno.env.get("SHOP_ADDRESS") ?? "1177 Franklin Blvd, Cambridge, ON";
      const jr = await call(`${url}/rest/v1/install_jobs?select=address,city,starts_at&address=neq.&day=gte.${new Date().toISOString().slice(0, 10)}&order=starts_at&limit=1`, { headers: db });
      const job = jr.ok ? ((await jr.json().catch(() => [])) as { address: string; city: string; starts_at: string }[])[0] : undefined;
      if (!job) return json({ ok: false, error: "No install with an address from today on" });
      const to = /ON|Ontario/.test(job.address) ? job.address : `${job.address}, Ontario, Canada`;
      const leg = async (at?: string) => {
        const r = await call("https://routes.googleapis.com/directions/v2:computeRoutes", { method: "POST",
          headers: { "Content-Type": "application/json", "X-Goog-Api-Key": gkey, "X-Goog-FieldMask": "routes.duration,routes.distanceMeters" },
          body: JSON.stringify({ origin: { address: shop }, destination: { address: to }, travelMode: "DRIVE", routingPreference: "TRAFFIC_AWARE_OPTIMAL",
            ...(at ? { departureTime: at, trafficModel: "BEST_GUESS" } : {}) }) });
        const g = await r.json().catch(() => ({}));
        const rt = g?.routes?.[0];
        return r.ok && rt ? { minutes: Math.round(parseInt(String(rt.duration)) / 60), km: Math.round((rt.distanceMeters ?? 0) / 100) / 10 }
                          : { error: `Google said ${r.status}: ${JSON.stringify(g?.error?.message ?? g).slice(0, 200)}` };
      };
      const start = Date.parse(job.starts_at + "-05:00");
      const later = Number.isFinite(start) && start - 45 * 60000 > Date.now() + 120000 ? new Date(start - 45 * 60000).toISOString() : undefined;
      return json({ ok: true, to_town: job.city, now: await leg(), ...(later ? { leaving_at: later, predicted: await leg(later) } : {}) });
    }

    // once a minute at most
    const last = await call(`${url}/rest/v1/titan_check?select=at&order=at.desc&limit=1`, { headers: db });
    const prev = last.ok ? ((await last.json().catch(() => [])) as { at: string }[])[0] : undefined;
    if (prev && Date.now() - Date.parse(prev.at) < 60000) return json({ ok: true, waited: true, note: "Checked under a minute ago" });

    let status = 0, rows: Record<string, unknown>[] = [], note = "";
    try {
      let r = await call(api, { headers: { Accept: "application/json", Authorization: `Access-Key ${key}`, Token: tok } });
      // refused: try once with the two values the other way round, in case
      // they went into each other's secret (the answer says which worked)
      if (r.status === 401) {
        const again = await call(api, { headers: { Accept: "application/json", Authorization: `Access-Key ${tok}`, Token: key } });
        if (again.ok || again.status === 204) { r = again; note = "Worked with TITAN_ACCESS_KEY and TITAN_TOKEN swapped. "; }
      }
      // and once on the version 1 address, in case only "Current Locations" (not V2) is on
      if (r.status === 401) {
        const v1 = await call(api.replace("/api/v2/", "/api/v1/"), { headers: { Accept: "application/json", Authorization: `Access-Key ${key}`, Token: tok } });
        if (v1.ok || v1.status === 204) { r = v1; note += "Worked on the version 1 address. "; }
        else note += `Version 1 address said ${v1.status}. `;
      }
      status = r.status;
      const text = await r.text();
      if (r.ok && text.trim()) {
        const body = JSON.parse(text);
        const list = Array.isArray(body) ? body : [];
        rows = list.map((o: Record<string, unknown>) => ({
          name: o.deviceName ?? null, unit_number: o.deviceUnitNumber ?? null, group: o.group ?? null,
          asset_type: o.assetType ?? null, at: o.eventTimeUTC ?? null,
          lat: o.latitude ?? null, lng: o.longitude ?? null, speed_kph: o.speedKph ?? null,
          odometer_km: o.odometerKm ?? null, ignition: o.ignitionStatus ?? null, landmark: o.insideLandmark ?? null,
        }));
      } else if (r.status === 204) note = "Titan answered: no units";
      else note += `Titan said ${r.status}: ${text.slice(0, 300)}` + ` (key ${key.length} characters, token ${tok.length} characters)`;
    } catch (e) { note = `Could not reach Titan: ${(e as Error)?.message ?? e}`; }

    await call(`${url}/rest/v1/titan_check`, { method: "POST", headers: { ...db, Prefer: "return=minimal" },
      body: JSON.stringify({ http_status: status || null, units: rows.length, rows, note: note || null }) });
    return json({ ok: status >= 200 && status < 300, status, units: rows.length, note: note || undefined });
  } catch (e) {
    return json({ error: (e as Error)?.message ?? "Something went wrong" }, 500);
  }
});
