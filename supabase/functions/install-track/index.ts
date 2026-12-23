// Supabase Edge Function: install-track
//
// Installer App, Tools 3.113 (Andrew 23 Dec 2026): "an automatic email to
// the customer with live tracking installers are on their way. Track them."
// The customer's tracking page (dealers.gidc.ca/track.html?t=...) asks this
// with the private token from their On Our Way email. Nobody signs in.
//
// It gives back only: the customer's first name, the truck's position and
// when it was there, the drive time left, and Titan's own share link for the
// truck if Titan gave us one (Andrew: "they offer one that we can build onto
// a Grinyer themed form"). Never the address, never another job. The link
// works from the On Our Way email until the truck arrives (the installer taps
// Arrived, or signs off) or 6 hours pass, whichever is first.
//
// Deploy:  named exactly install-track, Verify JWT OFF (customers have no
//          login; the token is the key). Needs sql/installer.sql.
// Secrets: the same TITAN_ACCESS_KEY, TITAN_TOKEN, TITAN_API_URL and
//          GOOGLE_MAPS_KEY as the installer function.

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json", "Cache-Control": "no-store" } });
const DEADLINE_MS = 15000;
const clean = (v: unknown, n = 200) => String(v ?? "").replace(/[\u0000-\u001f]+/g, " ").replace(/\s+/g, " ").trim().slice(0, n);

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

const pick = (o: Record<string, unknown>, names: string[]) => {
  for (const n of names) for (const k of Object.keys(o)) if (k.toLowerCase() === n.toLowerCase() && o[k] != null && o[k] !== "") return o[k];
  return undefined;
};
function readTitan(body: unknown): { unit: string; lat: number; lng: number; speed: number | null; heading: number | null; at: string | null }[] {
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
    unit: clean(pick(o, ["unitName", "unit_name", "vehicleName", "vehicle_name", "name", "label", "unit", "unitId", "unit_id", "vehicleId", "id"]), 80),
    lat: Number(pick(o, ["latitude", "lat"])), lng: Number(pick(o, ["longitude", "lng", "lon", "long"])),
    speed: Number.isFinite(Number(pick(o, ["speed", "speedKph", "speed_kph"]))) ? Number(pick(o, ["speed", "speedKph", "speed_kph"])) : null,
    heading: Number.isFinite(Number(pick(o, ["heading", "direction", "bearing"]))) ? Number(pick(o, ["heading", "direction", "bearing"])) : null,
    at: (() => { const t = pick(o, ["timestamp", "dateTime", "date_time", "gpsTime", "gps_time", "time", "lastUpdate", "last_update"]); const d = t ? new Date(String(t)) : null; return d && !isNaN(+d) ? d.toISOString() : null; })(),
  })).filter((r) => Number.isFinite(r.lat) && Number.isFinite(r.lng) && Math.abs(r.lat) <= 90 && Math.abs(r.lng) <= 180);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL") ?? "";
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    if (!url || !service) return json({ error: "Not set up" }, 500);
    const sj = { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "application/json" };
    const rest = (what: string, path: string, init: RequestInit = {}) =>
      call(what, `${url}/rest/v1/${path}`, { ...init, headers: { ...sj, ...(init.headers ?? {}) } });
    let body: Record<string, unknown>;
    try { body = await req.json(); } catch { return json({ error: "Bad request" }, 400); }
    const t = String(body.t ?? "");
    if (!/^[0-9a-f]{36}$/.test(t)) return json({ status: "unknown" }, 404);
    const lr = await rest("the link", `install_tracking?token=eq.${t}&select=*`);
    const link = ((lr.ok ? await lr.json().catch(() => []) : []) as { appt_id: number; truck: string; expires_at: string; ended_at: string | null }[])[0];
    if (!link) return json({ status: "unknown" }, 404);
    const jr = await rest("the job", `install_jobs?appt_id=eq.${link.appt_id}&select=first_name,address,city,starts_at`);
    const job = ((jr.ok ? await jr.json().catch(() => []) : []) as { first_name: string | null; address: string | null; city: string | null; starts_at: string }[])[0];
    const first = clean(job?.first_name, 40);
    if (link.ended_at) return json({ status: "arrived", first });
    if (Date.parse(link.expires_at) < Date.now()) return json({ status: "ended", first });

    const tr = await rest("the truck", `install_trucks?truck=eq.${encodeURIComponent(link.truck)}&select=*`);
    let truck = ((tr.ok ? await tr.json().catch(() => []) : []) as Record<string, unknown>[])[0] ?? {};
    const key = Deno.env.get("TITAN_ACCESS_KEY") ?? "", tok = Deno.env.get("TITAN_TOKEN") ?? "", api = Deno.env.get("TITAN_API_URL") ?? "";
    const polled = truck.polled_at ? Date.parse(String(truck.polled_at)) : 0;
    if (key && tok && api && Date.now() - polled > 55000) {
      await rest("claim the poll", `install_trucks?truck=eq.${encodeURIComponent(link.truck)}`, { method: "PATCH",
        headers: { Prefer: "return=minimal" }, body: JSON.stringify({ polled_at: new Date().toISOString() }) });
      try {
        const r = await call("titan current locations", api, { headers: { Accept: "application/json", "X-Access-Key": key, "X-Token": tok,
          AccessKey: key, Token: tok, Authorization: `Basic ${btoa(`${key}:${tok}`)}` } });
        if (r.ok) {
          const got = readTitan(await r.json().catch(() => null));
          const unit = String(truck.titan_unit ?? link.truck).toLowerCase();
          const hit = got.find((g) => g.unit.toLowerCase() === unit) ?? got.find((g) => g.unit.toLowerCase().includes(unit));
          if (hit) {
            const upd = { lat: hit.lat, lng: hit.lng, speed_kmh: hit.speed, heading: hit.heading, located_at: hit.at ?? new Date().toISOString(), sample: false };
            await rest("save position", `install_trucks?truck=eq.${encodeURIComponent(link.truck)}`, { method: "PATCH", body: JSON.stringify(upd) });
            truck = { ...truck, ...upd };
          }
        }
      } catch (e) { console.log("titan: " + ((e as Error)?.message ?? e)); }
    }
    let minutes: number | null = null;
    const gkey = Deno.env.get("GOOGLE_MAPS_KEY") ?? "";
    if (gkey && truck.lat != null && truck.lng != null && job?.address) {
      const r = await call("google routes", "https://routes.googleapis.com/directions/v2:computeRoutes", {
        method: "POST", headers: { "Content-Type": "application/json", "X-Goog-Api-Key": gkey, "X-Goog-FieldMask": "routes.duration" },
        body: JSON.stringify({ origin: { location: { latLng: { latitude: Number(truck.lat), longitude: Number(truck.lng) } } },
          destination: { address: `${job.address}${job.city && !job.address.includes(job.city) ? ", " + job.city : ""}, Ontario, Canada` },
          travelMode: "DRIVE", routingPreference: "TRAFFIC_AWARE" }),
      }).catch(() => null);
      const g = r && r.ok ? await r.json().catch(() => ({})) : {};
      const s = parseInt(String(g?.routes?.[0]?.duration ?? ""), 10);
      if (Number.isFinite(s)) minutes = Math.max(1, Math.round(s / 60));
    }
    return json({
      status: "on_way", first,
      truck: truck.lat != null ? { lat: Number(truck.lat), lng: Number(truck.lng), heading: truck.heading ?? null, at: truck.located_at ?? null } : null,
      minutes, share_url: truck.share_url ?? null, ends: link.expires_at,
    });
  } catch (e) {
    console.log("failed: " + ((e as Error)?.message ?? e));
    return json({ error: "Try again in a moment" }, 502);
  }
});
