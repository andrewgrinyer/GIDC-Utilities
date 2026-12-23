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
