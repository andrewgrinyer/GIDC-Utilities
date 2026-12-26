// Supabase Edge Function: hw-code-lookup
//
// Andrew, 23 December: the Pick Hardware screen (tools site, orders/) scans
// the bar code on each hardware box. barcodelookup.com finds most of what we
// stock (handles, hinges, mag catches, caulking), with a photo. A code is
// looked up ONCE: the answer is kept in hw_lookups, and every later scan, on
// picking or on the installer's truck loading, reads our own tables and never
// calls barcodelookup again. What the box IS (which pick row it fills) is
// confirmed by staff with Teach This Code and saved in hw_codes
// (sql/order-page.sql), so nothing is ever guessed from a store title.
//
// Called by the page with the signed in person's token. It first asks the
// database, AS THE CALLER, whether that person may pick hardware
// (can_pick_hardware), so nobody else can spend the lookups.
//
// Body: {"code": "061045191894"}   (8, 12, 13 or 14 digits)
// Answer: {found, title, brand, mpn, category, photo_url, cached}
//         or {found:false, reason} (not found, no key yet, over the limit)
//
// Deploy: named exactly hw-code-lookup, Verify JWT on.
// Secrets it reads, under Edge Functions, Secrets:
//   BARCODELOOKUP_API_KEY   the barcodelookup.com API key (Andrew adds it)
//   SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY  (Supabase sets these)
//
// No imports, on purpose, the same as cut-check-alert.

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

async function call(what: string, url: string, init: RequestInit, ms = 15000) {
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

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL") ?? "";
    const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const key = Deno.env.get("BARCODELOOKUP_API_KEY") ?? "";
    const auth = req.headers.get("Authorization") ?? "";
    if (!auth) return json({ error: "Sign in first" }, 401);

    const body = await req.json().catch(() => ({}));
    // Andrew 23 Dec: "look up to see if there is a bar code for the Dempsey
    // Rosewood". A search by words or item number, for the office only: the
    // install Action with the service key, or a signed in admin. Nothing is
    // saved; the answer is just shown.
    if (typeof body?.search === "string" && body.search.trim()) {
      // Verify JWT is on, so the gateway has checked the token's signature: a
      // service role token (the install Action) is read from its own claim.
      let claim: any = {};
      try { const b64 = (auth.split(" ")[1] || "").split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
            claim = JSON.parse(atob(b64 + "=".repeat((4 - b64.length % 4) % 4))); } catch { /* not a JWT */ }
      const isServer = auth === `Bearer ${service}` || claim?.role === "service_role";
      if (!isServer) {
        const me = await call("who", `${url}/rest/v1/profiles?select=role&id=eq.${encodeURIComponent(claim?.sub || "")}`,
          { headers: { apikey: anon, Authorization: auth } });
        const role = me.ok ? (await me.json())[0]?.role : null;
        if (role !== "admin") return json({ error: "Admins only" }, 403);
      }
      if (!key) return json({ error: "The barcodelookup.com key is not set up yet." });
      const q = body.search.trim().slice(0, 120), by = body.by === "mpn" ? "mpn" : "search";
      const r = await call("barcodelookup search", `https://api.barcodelookup.com/v3/products?${by}=${encodeURIComponent(q)}&formatted=y&key=${encodeURIComponent(key)}`, {});
      if (!r.ok) return json({ search: q, status: r.status, products: [] });
      const j = await r.json().catch(() => ({}));
      return json({ search: q, by, products: (j?.products ?? []).slice(0, 20).map((p: any) => ({
        barcode: p.barcode_number, title: p.title, mpn: p.mpn || p.model, color: p.color, size: p.size, brand: p.brand })) });
    }
    const code = String(body?.code ?? "").replace(/\D/g, "");
    if (![8, 12, 13, 14].includes(code.length)) return json({ found: false, reason: "Not a product bar code (needs 8, 12, 13 or 14 digits)" });

    // 1. may this person pick hardware? (asked as the caller)
    const asCaller = { apikey: anon, Authorization: auth, "Content-Type": "application/json" };
    const may = await call("may pick", `${url}/rest/v1/rpc/can_pick_hardware`, { method: "POST", headers: asCaller, body: "{}" });
    if (!may.ok || (await may.json()) !== true) return json({ error: "Not allowed" }, 403);

    // 2. looked up before? (the same digits, or the same GTIN padded)
    const asServer = { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "application/json" };
    const pad = code.padStart(14, "0");
    const forms = Array.from(new Set([code, pad, pad.replace(/^0+/, "").padStart(12, "0"), pad.slice(1)])).filter((c) => c.length >= 8);
    const seen = await call("cache", `${url}/rest/v1/hw_lookups?select=*&code=in.(${forms.join(",")})&limit=1`, { headers: asServer });
    const hit = seen.ok ? (await seen.json())[0] : null;
    if (hit) return json({ found: hit.found, title: hit.title, brand: hit.brand, mpn: hit.mpn, category: hit.category, photo_url: hit.photo_url, cached: true });

    if (!key) return json({ found: false, reason: "The barcodelookup.com key is not set up yet. Teach This Code still works." });

    // 3. ask barcodelookup.com once
    const r = await call("barcodelookup", `https://api.barcodelookup.com/v3/products?barcode=${encodeURIComponent(code)}&key=${encodeURIComponent(key)}`, {});
    if (r.status === 429) return json({ found: false, reason: "barcodelookup.com limit reached for now. Teach This Code still works." });
    if (r.status === 403) return json({ found: false, reason: "barcodelookup.com refused the key. Check BARCODELOOKUP_API_KEY." });
    let p: Record<string, any> | null = null;
    if (r.ok) { const j = await r.json().catch(() => null); p = j?.products?.[0] ?? null; }
    else if (r.status !== 404) return json({ found: false, reason: `barcodelookup.com answered ${r.status}. Try again or Teach This Code.` });

    const row = {
      p_code: code, p_found: !!p, p_title: p?.title ?? null, p_brand: p?.brand || p?.manufacturer || null, p_mpn: p?.mpn || p?.model || null,
      p_category: p?.category ?? null, p_photo: (Array.isArray(p?.images) && p.images[0]) || null,
      p_raw: p ? { title: p.title, brand: p.brand, manufacturer: p.manufacturer, mpn: p.mpn, model: p.model, color: p.color,
                   size: p.size, description: p.description, images: p.images, barcode_number: p.barcode_number } : null,
    };
    // keep it (a "not found" is kept too, so it is not paid for again)
    await call("keep", `${url}/rest/v1/rpc/hw_lookup_save`, { method: "POST", headers: asServer, body: JSON.stringify(row) });
    return json({ found: row.p_found, title: row.p_title, brand: row.p_brand, mpn: row.p_mpn, category: row.p_category, photo_url: row.p_photo, cached: false });
  } catch (e) {
    console.error(e);
    return json({ found: false, reason: (e as Error)?.message ?? String(e) }, 500);
  }
});
