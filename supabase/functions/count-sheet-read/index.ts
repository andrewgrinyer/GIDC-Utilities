// Supabase Edge Function: count-sheet-read
//
// Reads the handwritten counts off a photo of a count sheet. Andrew,
// 30 November: print a count sheet from each material tracker, hand it
// out for an on hand count, then "take a photo of the hand written counts
// and upload it here to entry".
//
// The page (tools-site/countsheet.js) sends the photos, shrunk to 2000
// pixels, with the list exactly as it was printed: row number, short
// code, name, unit. This asks Claude to read each box and sends back a
// number for each row, marked unclear where it is hard to read. It saves
// NOTHING. The page shows every number to check and change, and only the
// person pressing Save writes counts, through the usual database rules.
//
// Who may call it: anybody who may change at least one of the lists
// (Order Supplies, Paint or Door Inventory), asked of the database as the
// caller through the existing helpers can_use_supplies(), can_use_paint()
// and can_change_inventory(). An allowlist: a login none of them admits
// gets nothing, and so does a dealer.
//
// Deploy:  Supabase dashboard, Edge Functions, Deploy a new function, Via
//          Editor, named exactly count-sheet-read. Paste this in and
//          deploy. Leave Verify JWT on.
//
// Secrets it reads, under Edge Functions, Secrets:
//   ANTHROPIC_API_KEY   required. A key from console.anthropic.com.
//   SUPABASE_URL, SUPABASE_ANON_KEY   already there in every function.
//
// No imports, like the others: plain HTTP with a deadline on every call,
// so it pastes straight into the dashboard editor.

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

const MODEL = "claude-opus-5-5";
const MAX_IMAGES = 8;
const MAX_IMAGE_CHARS = 7_000_000; // base64, about 5 MB

async function call(what: string, url: string, init: RequestInit, ms: number) {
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

// Asked of the database as the caller. A helper that is not there (its
// SQL never run) simply says no.
async function mayCount(auth: string): Promise<boolean> {
  const base = Deno.env.get("SUPABASE_URL") ?? "";
  const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const ask = async (fn: string) => {
    try {
      const r = await call(`rpc ${fn}`, `${base}/rest/v1/rpc/${fn}`, {
        method: "POST",
        headers: { apikey: anon, Authorization: auth, "Content-Type": "application/json" },
        body: "{}",
      }, 10000);
      return r.ok && (await r.json()) === true;
    } catch {
      return false;
    }
  };
  const said = await Promise.all(["can_use_supplies", "can_use_paint", "can_change_inventory"].map(ask));
  return said.some(Boolean);
}

type Item = { row: number; code: string; name: string; sub?: string; unit?: string };

const SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["sheet", "rows", "extra", "problems"],
  properties: {
    sheet: {
      type: "object",
      additionalProperties: false,
      required: ["list_seen", "counted_by", "date_counted", "pages_seen"],
      properties: {
        list_seen: { type: "string" },
        counted_by: { type: "string" },
        date_counted: { type: "string" },
        pages_seen: { type: "string" },
      },
    },
    rows: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["row", "code", "name", "count", "unclear", "comment"],
        properties: {
          row: { type: "integer" },
          code: { type: "string" },
          name: { type: "string" },
          count: { type: "string" },
          unclear: { type: "boolean" },
          comment: { type: "string" },
        },
      },
    },
    extra: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["written", "count"],
        properties: { written: { type: "string" }, count: { type: "string" } },
      },
    },
    problems: { type: "string" },
  },
};

function prompt(list: string, prefix: string, today: string, items: Item[], pages: number) {
  const table = items.map((i) =>
    `${i.row}\t${i.code}\t${i.name}${i.sub ? ` (${i.sub})` : ""}\t${i.unit ?? ""}`
  ).join("\n");
  return `These ${pages === 1 ? "is a photo" : `are ${pages} photos`} of a printed stock count sheet from a door factory, ` +
    `filled in by hand by an employee doing an on hand count. The list is "${list}" (${prefix}). ` +
    `Each printed row has a row number, a short code, the item name, a unit, and a box where the count is handwritten.\n\n` +
    `This is every row exactly as printed (row, code, item, unit):\n${table}\n\n` +
    `Read the handwritten count in the box of every row you can see, and return one entry per row with its printed row number, ` +
    `code and name. Rules:\n` +
    `- count: the number as written, digits only, with a decimal point if there is one ("12", "0", "2.5"). ` +
    `Write fractions as written ("1/2", "3 1/2"). An empty box is "". A dash, a line or the word none or nil means "0". ` +
    `If the counter crossed out a number and wrote another, give the one they meant.\n` +
    `- Match each handwritten number to its row by following the printed row across the page; take care not to slip a row ` +
    `up or down. Check the row number and the code on the same line.\n` +
    `- unclear: true when you are not sure of the number (a 1 or 7, a 4 or 9, a 0 or 6, smudged, cut off, or it could ` +
    `belong to the next row). Say why in comment. Do not guess silently.\n` +
    `- Leave out rows you cannot see on any photo; do not invent a count for them.\n` +
    `- Anything written in the "Found but not on this list" lines goes in extra, with what was written and its count.\n` +
    `- sheet.counted_by: the name on the "Counted by" line, or "". sheet.date_counted: the date on the "Date counted" line ` +
    `as YYYY-MM-DD, or "" if none. Today is ${today}, so a date with no year is this year, never after today.\n` +
    `- problems: one or two plain sentences on anything the office should know (a page missing, a photo too blurry, ` +
    `notes written in the margin), or "".`;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const auth = req.headers.get("Authorization") ?? "";
  if (!auth) return json({ error: "Sign in first." }, 401);
  if (!(await mayCount(auth))) {
    return json({ error: "Only the people who keep the supplies, paint or door inventory can enter counts." }, 403);
  }

  const key = Deno.env.get("ANTHROPIC_API_KEY");
  if (!key) return json({ error: "The photo reader has no ANTHROPIC_API_KEY in Supabase, Edge Functions, Secrets." }, 500);

  let body: { list?: string; prefix?: string; today?: string; items?: Item[]; images?: string[] };
  try {
    body = await req.json();
  } catch {
    return json({ error: "That was not a count sheet request." }, 400);
  }
  const items = (body.items ?? []).filter((i) => i && i.code && i.name).slice(0, 600);
  const images = (body.images ?? []).filter((s) => typeof s === "string" && s.length > 100);
  if (!items.length) return json({ error: "The list came with no items." }, 400);
  if (!images.length) return json({ error: "No photo came with it." }, 400);
  if (images.length > MAX_IMAGES) return json({ error: `At most ${MAX_IMAGES} photos at once.` }, 400);
  if (images.some((s) => s.length > MAX_IMAGE_CHARS)) return json({ error: "A photo is too large. Take it again at a normal size." }, 400);
  const today = /^\d{4}-\d{2}-\d{2}$/.test(body.today ?? "") ? body.today! : new Date().toISOString().slice(0, 10);

  const content = [
    ...images.map((data) => ({ type: "image", source: { type: "base64", media_type: "image/jpeg", data } })),
    { type: "text", text: prompt(String(body.list ?? "Supplies"), String(body.prefix ?? ""), today, items, images.length) },
  ];

  let r: Response;
  try {
    r = await call("anthropic", "https://api.anthropic.com/v1/messages", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-api-key": key,
        "anthropic-version": "2026-10-21",
        "anthropic-beta": "server-side-fallback-2026-07-01",
      },
      body: JSON.stringify({
        model: MODEL,
        max_tokens: 16000,
        fallbacks: "default",
        output_config: { effort: "high", format: { type: "json_schema", schema: SCHEMA } },
        messages: [{ role: "user", content }],
      }),
    }, 140000);
  } catch (e) {
    return json({ error: `The photo reader did not answer in time (${(e as Error).message}). Try fewer photos at once.` }, 504);
  }
  const out = await r.json().catch(() => ({}));
  if (!r.ok) {
    console.log("anthropic error", JSON.stringify(out).slice(0, 500));
    const why = out?.error?.message ?? `status ${r.status}`;
    return json({ error: `The photo reader refused it: ${why}` }, 502);
  }
  if (out.stop_reason === "refusal") return json({ error: "The photo reader would not read this photo. Enter the counts by hand." }, 502);
  if (out.stop_reason === "max_tokens") return json({ error: "The sheet was too long to read in one go. Send fewer pages at once." }, 502);
  const text = (out.content ?? []).filter((b: { type: string }) => b.type === "text").map((b: { text: string }) => b.text).join("");
  let read;
  try {
    read = JSON.parse(text);
  } catch {
    console.log("unreadable answer", text.slice(0, 500));
    return json({ error: "The photo reader's answer could not be understood. Try again." }, 502);
  }
  console.log(`read ${read.rows?.length ?? 0} rows of ${items.length}, ${images.length} photos, ` +
    `${out.usage?.input_tokens ?? "?"} in ${out.usage?.output_tokens ?? "?"} out`);
  return json(read);
});
