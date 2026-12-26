// Supabase Edge Function: hw-label-read
//
// Andrew, 23 December: "the photo app isn't working ... maybe we should try
// the ai option?". The Read Labels button on Pick Hardware (tools site,
// orders/) sends the photo here, and Claude copies the printed words on each
// box label: the item number and the words. Claude only READS. What a label
// is, and whether it fits the order, is decided afterwards by the page
// calling hw_pick_labels (sql/order-page.sql 7c) with the same strict rules
// as a scanned box. A label Claude can't read with certainty comes back
// unclear and is shown as Could Not Read.
//
// Called by the page with the signed in person's token. The database is
// asked AS THE CALLER (hw_label_read_start) whether that person may pick
// hardware and whether today's limit is reached; the same photo read again
// gets the saved answer and costs nothing. Every read is logged with its
// cost (hw_label_reads).
//
// Body:   {"order": 5217, "photo": "<sha256 of the photo>", "image": "<base64 jpeg>"}
// Answer: {ok, labels: [{mpn, text, clear, box: {x0,y0,x1,y1}}], cached, cost_usd}
//         or {ok:false, message}
//
// Deploy: named exactly hw-label-read, Verify JWT on.
// Secrets it reads, under Edge Functions, Secrets:
//   ANTHROPIC_API_KEY   the Claude API key (Andrew adds it)
//   SUPABASE_URL, SUPABASE_ANON_KEY  (Supabase sets these)

import Anthropic from "npm:@anthropic-ai/sdk@1.25.0";

const MODEL = "claude-opus-5-6";
const PRICE_IN = 4 / 1e6, PRICE_OUT = 20 / 1e6;   // US dollars per token, Claude Opus 5.6

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const SYSTEM = `You copy the printed text on door hardware box labels in a photo taken in a shop (Schlage handles, hinges, door stops, tracks and the like).

Your only job is to copy what is printed. Never guess, correct, translate or complete a word or a number. If you are not certain of a character, the label is not clear.

Make one entry for every separate box label you can see, even when several boxes look the same. For each label:
- item_number: the manufacturer item or part number exactly as printed, keeping its spaces (on a Schlage label it looks like "FC21 DMP 622 RWD" or "F10 LAT 619"). Use null when the label has none or it is not fully readable.
- words: the printed words that describe the product, in reading order, copied exactly: style, function, finish, trim, size, colour, product name (for example "Dempsey Lever Rosewood Decorative Trim Combined Passage/Privacy Matte Black"). Leave out the brand slogan, addresses, warnings, lot or date codes and bar code digits.
- clear: false when any part of the item number or the words is blurred, cut off, covered, in glare or too small to read with certainty. true only when everything you copied is certain.
- box: the label's outline in pixels of this image: left, top, right, bottom.

Labels can be tilted, sideways or upside down: read them at any angle. When a newer label is stuck over an older one, copy only the label on top and ignore the one underneath. A label you can see only part of is not clear. Do not make an entry for a bar code, a sticker with no words, or a box with no label facing the camera.`;

const SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["labels"],
  properties: {
    labels: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["item_number", "words", "clear", "box"],
        properties: {
          item_number: { type: ["string", "null"] },
          words: { type: "string" },
          clear: { type: "boolean" },
          box: { type: "array", items: { type: "integer" } },
        },
      },
    },
  },
};

async function rpc(url: string, anon: string, auth: string, fn: string, args: unknown) {
  const r = await fetch(`${url}/rest/v1/rpc/${fn}`, {
    method: "POST",
    headers: { apikey: anon, Authorization: auth, "Content-Type": "application/json" },
    body: JSON.stringify(args),
  });
  const t = await r.text();
  if (!r.ok) throw new Error(`${fn}: ${r.status} ${t.slice(0, 200)}`);
  return JSON.parse(t);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const url = Deno.env.get("SUPABASE_URL") ?? "";
  const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const key = Deno.env.get("ANTHROPIC_API_KEY") ?? "";
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth) return json({ error: "Sign in first" }, 401);
  let id = 0, claim: any = {};
  try {
    const body = await req.json().catch(() => ({}));
    const order = Number(body?.order) || null;
    const photo = String(body?.photo ?? "");
    const image = String(body?.image ?? "").replace(/^data:image\/jpeg;base64,/, "");
    if (!image || image.length > 6_500_000) return json({ ok: false, message: "That photo is too big or empty. Take it again." });

    // The install Action's test (service role token, checked by the gateway):
    // reads a sample photo and reports, with no order and nothing logged.
    try { const b64 = (auth.split(" ")[1] || "").split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
          claim = JSON.parse(atob(b64 + "=".repeat((4 - b64.length % 4) % 4))); } catch { /* not a JWT */ }
    const test = body?.test === true && claim?.role === "service_role";
    if (!test) {
      const start = await rpc(url, anon, auth, "hw_label_read_start", { p_order: order, p_photo: photo });
      if (!start.ok) return json({ ok: false, message: start.message });
      if (start.cached) return json({ ok: true, cached: true, labels: start.labels, cost_usd: 0 });
      id = start.id;
    }
    if (!key) throw new Error("The label reader is not set up yet (no Claude key).");

    const t0 = Date.now();
    const client = new Anthropic({ apiKey: key, timeout: 100_000, maxRetries: 1 });
    const res = await client.beta.messages.create({
      model: MODEL,
      max_tokens: 16000,
      betas: ["server-side-fallback-2026-07-01"],
      fallbacks: "default",
      thinking: { type: "adaptive" },
      output_config: { effort: "medium", format: { type: "json_schema", schema: SCHEMA } },
      system: SYSTEM,
      messages: [{
        role: "user",
        content: [
          { type: "image", source: { type: "base64", media_type: "image/jpeg", data: image } },
          { type: "text", text: "Copy every box label in this photo." },
        ],
      }],
    });
    const ms = Date.now() - t0;
    const inTok = (res.usage.input_tokens ?? 0) + (res.usage.cache_creation_input_tokens ?? 0) + (res.usage.cache_read_input_tokens ?? 0);
    const outTok = res.usage.output_tokens ?? 0;
    const cost = Math.round((inTok * PRICE_IN + outTok * PRICE_OUT) * 1e5) / 1e5;
    console.log(`read: ${res.stop_reason} in ${inTok} out ${outTok} $${cost} ${ms} ms`);
    if (res.stop_reason !== "end_turn") throw new Error(`The label reader stopped early (${res.stop_reason}). Take the photo again.`);
    let text = "";
    for (const b of res.content) if (b.type === "text") text = b.text;   // the JSON is in the last text block
    const got = JSON.parse(text);
    const labels = (Array.isArray(got?.labels) ? got.labels : []).slice(0, 60).map((l: any) => {
      const bx = Array.isArray(l?.box) && l.box.length === 4 ? l.box.map((v: unknown) => Math.max(0, Number(v) || 0)) : [0, 0, 0, 0];
      return {
        mpn: typeof l?.item_number === "string" ? l.item_number.trim().slice(0, 60) : null,
        text: String(l?.words ?? "").trim().slice(0, 300),
        clear: l?.clear === true,
        box: { x0: Math.min(bx[0], bx[2]), y0: Math.min(bx[1], bx[3]), x1: Math.max(bx[0], bx[2]), y1: Math.max(bx[1], bx[3]) },
      };
    });
    if (test) return json({ ok: true, test: true, labels, cost_usd: cost, ms, in_tokens: inTok, out_tokens: outTok, model: res.model });
    await rpc(url, anon, auth, "hw_label_read_done", { p_id: id, p_ok: true, p_labels: labels, p_model: res.model ?? MODEL,
      p_in: inTok, p_out: outTok, p_cost: cost, p_ms: ms });
    return json({ ok: true, cached: false, labels, cost_usd: cost, ms });
  } catch (e) {
    const msg = (e as Error)?.message ?? String(e);
    console.log(`failed: ${msg}`);
    if (id) await rpc(url, anon, auth, "hw_label_read_done", { p_id: id, p_ok: false, p_labels: null, p_model: MODEL,
      p_in: null, p_out: null, p_cost: null, p_ms: null, p_error: msg }).catch(() => {});
    if (claim?.role === "service_role") return json({ ok: false, error: msg });
    return json({ ok: false, message: msg.startsWith("The ") ? msg : "The label reader could not read that photo. Scan the boxes or try again." });
  }
});
