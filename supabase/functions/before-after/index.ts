// Supabase Edge Function: before-after
//
// Quotation Utility 2.99.5, Andrew 10 December 2026. The estimate can carry a
// Before And After page: the opening's own CompanyCam photo (the "before"),
// and an AI picture of the same doorway with the door style, paint colour and
// handle the customer chose (the "after"). Three afters are made each time;
// the rep ticks the ones that look right (none ticked = no page).
//
// Actions, one per call:
//   photos  the photos in the job's CompanyCam project (newest first). 2.99.6:
//           all of them; the app matches "Opening N" or the rep picks the opening.
//   make    one door photo (from CompanyCam, or 2.99.6 uploaded from the phone) -> optionally straightened (Andrew: no crooked
//           photos) -> three after pictures. All four are kept in the private
//           Storage bucket before-after under <job id>/ and short links come back.
//   links   short links again for pictures of a job (the estimate PDF uses them).
//
// The AI never sees a customer name or address: only the photo, the door
// style picture, the handle picture and plain words about the door.
//
// Rules from Andrew, written into the request every time:
//   - the new doors are the CONTRACT paint colour (crisp white for STD White),
//     never the off white of the old doors
//   - on a pair, the astragal is part of the new doors, same new colour
//   - the casing, walls and floor stay exactly as they are
//
// Who may use it: BEFORE_AFTER_ROLES (default "admin": Andrew tests on real
// jobs first). To open it to the reps later set it to "admin,user,sales" and
// turn it on in the app (BA_ROLES). Roles are an allowlist.
//
// Deploy:  Supabase, Edge Functions, Deploy a new function, Via Editor, named
//          exactly before-after. Paste this in. Leave "Verify JWT" on.
//
// Secrets (Edge Functions, Secrets):
//   GEMINI_API_KEY        Google AI Studio key (the default AI)
//   OPENAI_API_KEY        only if OpenAI is used instead
//   BEFORE_AFTER_AI       optional: "google" (default) or "openai"
//   GEMINI_IMAGE_MODEL    optional, default gemini-3.1-flash-image
//   OPENAI_IMAGE_MODEL    optional, default gpt-image-2
//   BEFORE_AFTER_ROLES    optional, default admin
//   COMPANYCAM_TOKEN      already there (the companycam function uses it)
//   APP_ORIGIN            optional, default https://measurement.gidc.ca (door and handle pictures)
//
// Needs sql/before-after.sql (the Storage bucket) and sql/companycam.sql.
// No imports, like the other functions.

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const CC = "https://api.companycam.com/v2";
const BUCKET = "before-after";
const DEADLINE_MS = 25000;
const AI_MS = 110000;
const MAX_IN = 15 * 1024 * 1024;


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

const clean = (v: unknown, n = 200) => String(v ?? "").replace(/[\u0000-\u001f]+/g, " ").replace(/\s+/g, " ").trim().slice(0, n);
const b64 = (u: Uint8Array) => { let s = ""; for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode(...u.subarray(i, i + 0x8000)); return btoa(s); };
const unb64 = (s: string) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
const mimeOf = (u: Uint8Array) => u[0] === 0x89 && u[1] === 0x50 ? "image/png" : u[0] === 0x52 && u[1] === 0x49 ? "image/webp" : "image/jpeg";

/* Paint colours as the AI should see them. Andrew 10 Dec: crisp and new,
   never the old doors' off white. */
const COLOURS: Record<string, string> = {
  "STD White": "a crisp, bright, clean pure white (factory painted, satin). Not cream, not ivory, not off white",
  "Extra White": "Sherwin Williams Extra White, a crisp bright white",
  "Pure White": "Sherwin Williams Pure White, a clean soft white",
  "Alabaster": "Sherwin Williams Alabaster, a soft warm white, freshly painted",
  "Pearly White": "Sherwin Williams Pearly White, a warm creamy white, freshly painted",
  "Chantilly Lace": "Benjamin Moore Chantilly Lace, a crisp clean white",
  "Decorators White": "Benjamin Moore Decorators White, a cool clean white",
  "Expresso": "a deep espresso brown",
};

type Door = {
  style?: string; family?: string; doorType?: string; colour?: string; frame?: string; insert?: string;
  handle?: string; handleKind?: string; handleType?: string; finish?: string; leaves?: number;
  lever?: boolean; rose?: string; roseOther?: boolean;
};

/* 2.99.8, Andrew 11 Dec: "it cannot change the style of the door ... it has
   to be exactly that door". The AI was changing the panel pattern and adding
   glass. The door is spelled out from its name where the name says it
   (panel count, glass or no glass), and image 2 is to be copied, never
   redesigned. */
export function doorRules(style: string, ref: boolean): string[] {
  const n = /(\d+)\s*Panel/i.exec(style), lites = /(\d+)\s*Lite/i.exec(style);
  const glassy = /lite|glass|mirror|glissade|louver|ventilated/i.test(style);
  const solid = !glassy && /panel|shaker|flush|slab|smooth|textured|arch|roman|square/i.test(style);
  const L: string[] = [];
  L.push(`THE DOOR DESIGN IS FIXED. The customer bought exactly the door "${style}"${ref ? " shown in image 2" : ""}. ` +
    `${ref ? "Copy image 2 exactly, as if it is the real product photo: " : "Show that exact door: "}the same number of panels, the same layout, the same panel shapes and proportions, the same edges and grooves.`);
  if (n) L.push(`This door has exactly ${n[1]} recessed panel${n[1] === "1" ? "" : "s"}${ref ? ", laid out as in image 2" : ""}. Not more, not fewer.`);
  if (lites) L.push(`This door has exactly ${lites[1]} glass lite${lites[1] === "1" ? "" : "s"}${ref ? ", laid out as in image 2" : ""}. Not more, not fewer.`);
  if (solid) L.push("This door has NO glass, NO windows, NO mirror and NO louvers. It is solid painted wood panels only.");
  else if (!glassy && ref) L.push("Use glass only if image 2 shows glass, and only where image 2 shows it.");
  L.push("Do NOT invent, redesign, simplify or decorate the door. Do NOT add glass, windows, extra panels, extra grooves, raised mouldings, arches, carvings, hardware or patterns that the chosen door does not have, and do not leave out any that it has. " +
    "If you are unsure about a detail, copy image 2. A different looking door is wrong, even if it looks nice.");
  return L;
}

/* 2.99.8, Andrew 11 Dec: "the handles need to be correctly done as well". The
   handle is spelled out (lever or knob, model, rose, finish, where it goes) and
   copied from its picture. Where Schlage has no photo of that lever on the
   chosen rose, image 3 shows it on another rose and the rose comes on its own
   as image 4. */
export function handleRules(d: Door, refs: { style: boolean; handle: boolean; rose?: boolean }, pair: boolean): string[] {
  const hn = refs.style ? 3 : 2, rn = hn + 1, lever = d.lever ?? /lever/i.test(String(d.handleKind ?? ""));
  const what = lever ? "lever" : "knob", rose = clean(d.rose, 30), fin = clean(d.finish, 30);
  const L: string[] = [];
  L.push(`THE HANDLE IS FIXED TOO. Image ${hn} is the ONLY handle allowed: every picture you make uses exactly this handle, never a different one. Remove every old handle, knob and rose completely. Put on the Schlage ${clean(d.handle, 40)} ${what}` +
    `${rose ? ` on the ${rose} rose` : ""} in ${fin}, copied exactly from image ${hn}: the same ${what} shape, the same rose${refs.rose ? ` (from image ${rn})` : ""}, the same finish and colour.`);
  if (refs.rose) L.push(`Image ${hn} shows the ${what} on a different rose: ignore that rose. The rose to use is the ${rose} rose in image ${rn}.`);
  L.push(`It is a ${what}${lever ? ", not a knob" : ", not a lever"}. Do not use any other handle design, no deadbolt, no keyhole, no extra plates or locks.`);
  L.push(pair
    ? "On the pair, put one handle on each door, both next to the astragal where the doors meet, at the same height as the old handles (about 36 inches from the floor). The two handles match."
    : "Put it on the same edge and at the same height as the old handle (about 36 inches from the floor), on the latch side, away from the hinges.");
  if (lever) L.push(`The lever points away from the latch edge, toward the hinge side${pair ? " of its own door" : ""}, level with the floor.`);
  L.push(`Keep the handle a realistic size for an interior door (the rose about 2.5 inches across) and finish it in ${fin} exactly as in the picture: chrome is bright mirror like silver, satin nickel is soft brushed silver, matte black is flat black, satin brass is soft brushed gold.`);
  return L;
}

export function afterPrompt(d: Door, refs: { style: boolean; handle: boolean; rose?: boolean }): string {
  const type = clean(d.doorType, 40), style = clean(d.style, 60);
  const gdl = /GDL/i.test(String(d.family ?? "")) || /^GDL/i.test(type);
  const pair = /double/i.test(type), bifold = /bifold/i.test(type), slide = /bypass|barn|pocket/i.test(type);
  const colour = COLOURS[clean(d.colour, 40)] ?? (clean(d.colour, 40) ? `${clean(d.colour, 40)}, freshly painted` : COLOURS["STD White"]);
  const mirror = /mirror/i.test(style);
  const L: string[] = [];
  L.push("Edit this real photo of a doorway in a customer's home. It is for a door replacement estimate, so it must look like a real photo taken after the new doors were installed.");
  L.push(`Image 1 is the BEFORE photo.${refs.style ? " Image 2 is the door style the customer chose." : ""}${refs.handle ? ` Image ${refs.style ? 3 : 2} is the handle they chose.` : ""}${refs.handle && refs.rose ? ` Image ${refs.style ? 4 : 3} is the rose (the round plate behind the handle) they chose.` : ""}`);
  L.push(`Replace ONLY the existing door or doors in the doorway with ${pair || bifold || slide ? "new " : ""}${pair ? "double doors (a pair)" : bifold ? "bifold doors" : slide ? `${type.replace(/^GDL\s*/i, "").toLowerCase()} sliding doors`.replace("bypass sliding", "sliding bypass") : "a new door"} in the style "${style}". The new door${pair || bifold || slide ? "s fill" : " fills"} the same opening.`);
  L.push(...doorRules(style, refs.style));
  if (pair || bifold || slide) L.push(`Every leaf is the same exact door design${refs.style ? " as image 2" : ""}.`);
  if (gdl) {
    L.push(`These are aluminum framed sliding closet doors.${d.frame ? ` Frame colour: ${clean(d.frame, 40)}.` : ""}${d.insert ? ` Panel inserts: ${clean(d.insert, 60)}.` : ""} No handles or knobs: the pull is part of the frame. Remove the old handles.`);
  } else {
    L.push(`Paint colour of the new doors: ${colour}. Do NOT keep or copy the colour of the old doors.`);
    if (pair) L.push("Where the two doors meet, the astragal (the vertical moulding strip) is part of the new doors: give it the same new colour. Do not leave it in the old colour.");
    if (refs.handle && d.handle) L.push(...handleRules(d, refs, pair));
    else if (/finger pull/i.test(String(d.handleType ?? ""))) L.push(`Use a small ${clean(d.handleType, 30).toLowerCase()} set into the door instead of a handle.`);
    else L.push("Keep a simple handle where the old one was.");
  }
  if (mirror) L.push("The mirror glass reflects the room in front of the doors realistically, with no person or camera visible in it.");
  L.push("Keep everything else exactly as it is: the door casing and trim (do not repaint it), walls, floor, ceiling, furniture and anything hanging on or near the door. Keep the room's real light and shadows on the new doors so they look installed.");
  // 2.99.13, Andrew 11 Dec: the trim disappeared on one side
  L.push("THE TRIM STAYS: the door casing (trim) on the LEFT side, the RIGHT side and across the TOP stays exactly as in image 1, the same width, shape and colour. Do not remove, cover, narrow or move any of it. The new doors sit inside the trim, in the same opening.");
  L.push("THE PHOTO MUST NOT MOVE: the same camera position, angle, zoom and crop as image 1. Do not straighten, rotate, stretch, zoom or crop it. Every wall, trim edge and object stays in exactly the same place in the picture. Only the doors and handles change.");
  L.push("Photorealistic. No text, labels, logos or watermarks. Return one image with exactly the same framing and size as image 1.");
  return L.join("\n");
}
/* 2.99.11, Andrew 11 Dec: back to the AI editing the photo ("the original method
   was working much better"), with a SUPER CLEAR prompt (his words), our own
   product pictures from grinyer.ca, and, when the doorway was found, a layout
   guide made by the app showing exactly where the doors, panels and handles go. */
export const EDIT_ORDER = ["before", "guide", "slab", "life", "handle", "rose"] as const;
export function editKeys(d: Door, refs: { guide: boolean; slab: boolean; life: boolean; handle: boolean; rose: boolean }): string[] {
  const type = clean(d.doorType, 40), gdl = /GDL/i.test(String(d.family ?? "")) || /^GDL/i.test(type), slide = /bypass|barn|pocket/i.test(type);
  const hasHandle = !gdl && !slide && !!(refs.handle && d.handle);
  return EDIT_ORDER.filter((k) => k === "before" || (refs as Record<string, boolean>)[k] && (k !== "handle" && k !== "rose" || hasHandle));
}
export function editPrompt(d: Door, refs: { guide: boolean; slab: boolean; life: boolean; handle: boolean; rose: boolean; empty?: boolean }): string {
  const type = clean(d.doorType, 40), style = clean(d.style, 60);
  const gdl = /GDL/i.test(String(d.family ?? "")) || /^GDL/i.test(type);
  const pair = /double/i.test(type), bifold = /bifold/i.test(type), slide = /bypass|barn|pocket/i.test(type);
  const colourName = clean(d.colour, 40) || "STD White";
  const colour = COLOURS[colourName] ?? `${colourName}, freshly painted`;
  const lever = d.lever ?? /lever/i.test(String(d.handleKind ?? ""));
  const what = lever ? "lever" : "knob", rose = clean(d.rose, 30), fin = clean(d.finish, 30);
  const hasHandle = !gdl && !slide && !!(refs.handle && d.handle);
  const count = pair ? "TWO doors (a pair of double doors) that meet in the middle" : bifold ? `${pair ? "four" : "two"} bifold panels`
    : slide ? "sliding bypass doors" : "ONE single door";
  // number the pictures in the order they are sent (editKeys gives the same order)
  const no: Record<string, number> = {}; editKeys(d, refs).forEach((k, i) => { no[k] = i + 1; });
  const L: string[] = [];
  L.push("TASK: Edit a real photo for a door company's estimate. The result must look like a real photograph of the SAME room, taken from the SAME spot, after our new doors were installed.");
  L.push("");
  L.push("THE PICTURES:");
  L.push(`Image ${no.before}: the customer's doorway as it is today (the BEFORE photo). This is the photo you edit.`);
  if (no.guide) L.push(`Image ${no.guide}: a LAYOUT GUIDE made by our software from image ${no.before}. It shows exactly where the new doors go, how many doors, the exact panel design, the paint colour and where the handles go. It looks flat and pasted in. Your job is to make it look real.`);
  if (no.slab) L.push(`Image ${no.slab}: our product photo of the exact door the customer bought, "${style}". Copy this door design exactly.`);
  if (no.life) L.push(`Image ${no.life}: the same door style installed in another home, only to show how the panels look in real light. Its paint colour and its room are NOT to be copied.`);
  if (no.handle) L.push(`Image ${no.handle}: the exact handle the customer bought: Schlage ${clean(d.handle, 40)} ${what}${rose ? ` on the ${rose} rose` : ""} in ${fin}.`);
  if (no.rose) L.push(`Image ${no.rose}: the ${rose} rose (the plate behind the handle) they chose. Image ${no.handle} may show the ${what} on a different rose: use this rose.`);
  L.push("");
  L.push("WHAT TO DO:");
  L.push(`${refs.empty ? "The doorway in image " + no.before + " has no door in it. Hang" : "Take out the old door" + (pair ? "s" : "") + " in image " + no.before + " and put in"} ${count}, style "${style}", filling the doorway exactly${no.guide ? ` where image ${no.guide} shows them` : ""}.`);
  L.push("");
  L.push("RULES. EVERY ONE MUST BE FOLLOWED:");
  let r = 1;
  L.push(`${r++}. DOOR DESIGN: exactly ${[no.guide && `image ${no.guide}`, no.slab && `image ${no.slab}`].filter(Boolean).join(" and ") || `the style "${style}"`}. ` +
    "The same number of panels, in the same places, with the same shapes and proportions. Do NOT invent, redesign, add or remove panels, glass, mouldings, grooves or decoration. " +
    "Do NOT keep the old door's design. If you are unsure, copy the picture.");
  const pn = /(\d+)\s*Panel/i.exec(style), ln = /(\d+)\s*Lite/i.exec(style);
  const glassy = /lite|glass|mirror|glissade|louver|ventilated/i.test(style);
  if (pn) L.push(`${r++}. PANELS: each door has exactly ${pn[1]} panel${pn[1] === "1" ? "" : "s"}.`);
  if (ln) L.push(`${r++}. GLASS: each door has exactly ${ln[1]} glass lite${ln[1] === "1" ? "" : "s"}.`);
  if (!glassy) L.push(`${r++}. NO GLASS: this door has no glass, no windows, no mirror and no louvers.`);
  L.push(`${r++}. NUMBER OF DOORS: ${count}.${no.guide ? ` The same as image ${no.guide}.` : ""}${pair ? " Both doors are the same design, mirror images of each other." : ""}`);
  if (!gdl) {
    L.push(`${r++}. COLOUR: ${colour}. Never the colour of the old doors.`);
    if (pair) L.push(`${r++}. ASTRAGAL: the strip where the two doors meet is part of the new doors and is the same new colour.`);
  } else L.push(`${r++}. These are aluminum framed closet doors.${d.frame ? ` Frame colour: ${clean(d.frame, 40)}.` : ""}${d.insert ? ` Panel inserts: ${clean(d.insert, 60)}.` : ""} No handles or knobs.`);
  if (hasHandle) {
    L.push(`${r++}. HANDLES: exactly image ${no.handle}: the same ${what} shape, the same rose${no.rose ? ` (image ${no.rose})` : ""}, the same finish (${fin}). It is a ${what}, not a ${lever ? "knob" : "lever"}. ` +
      `Remove every old handle, knob and plate. No deadbolt, no keyhole, no extra hardware.`);
    L.push(`${r++}. HANDLE POSITION: ${pair ? "one on each door, both next to the strip where the doors meet" : "one, on the latch edge (the side away from the hinges)"}, about 36 inches above the floor (a little below the middle of the door)${no.guide ? `, where image ${no.guide} shows them` : ""}.` +
      (lever ? ` Each lever points away from the edge it sits on, toward that door's hinges.` : ""));
  }
  L.push(`${r++}. KEEP EVERYTHING ELSE: the trim and casing around the door, walls, floor, ceiling, furniture, the camera position and the framing stay exactly as in image ${no.before}. Do not crop, zoom, rotate or move anything.`);
  L.push(`${r++}. LOOK REAL: real paint, real shadows inside the panel edges, the room's own light and shadows, and the same sharpness and grain as image ${no.before}.`);
  L.push(`${r++}. No text, labels, logos or watermarks. Return ONE image with exactly the same framing as image ${no.before}.`);
  return L.join("\n");
}
export const STRAIGHT_PROMPT =
  "Correct the perspective of this photo so the doorway is seen straight on: the vertical lines of the door frame perfectly vertical and its top level, " +
  "as if the photo was taken square to the wall. Change nothing else: the same doors, handles, colours, room and light. " +
  "Fill any new edge areas naturally from the room. No borders, no text.";

/* 2.99.9, Andrew 11 Dec: the AI kept drawing the wrong door pattern and handle,
   and the reps must not do anything extra. So the AI now only FINDS the doors
   (their four corners, as numbers); the app straightens the photo and puts in
   the real door picture and handle picture itself (always exact); the AI then
   only touches up light and shadow on that picture for the other options. */
export const CORNERS_PROMPT =
  "This photo shows a doorway in a home, taken for a door replacement. Find the main doorway: the opening inside the door frame where the new door or doors will hang. " +
  "It may have doors in it (one, or a pair) or it may be empty. Give the four corners of that opening, on the inside edges of the door frame (the jambs): " +
  "top left and top right where the side jambs meet the top of the opening, bottom left and bottom right where the side jambs meet the floor. " +
  "If doors are in it, that is the outline of the doors themselves, not the trim or casing around them. " +
  "Coordinates are numbers from 0 to 1000 across the image: x from the left edge (0) to the right edge (1000), y from the top edge (0) to the bottom edge (1000). " +
  "If part of the opening is outside the photo, estimate where that corner would be (it may be below 0 or above 1000). " +
  "Reply with JSON only, exactly in this form: " +
  '{"found":true,"empty":false,"top_left":{"x":0,"y":0},"top_right":{"x":0,"y":0},"bottom_right":{"x":0,"y":0},"bottom_left":{"x":0,"y":0},"leaves":2,"handles":[{"x":0,"y":0}]}. ' +
  "empty is true when there is no door in the opening. leaves is how many doors are in the opening. handles are the centres of any door handles or knobs. " +
  'If there is no doorway in the photo at all, reply {"found":false}.';
export function relightPrompt(refs: { style: boolean; handle: boolean }): string {
  return [
    "Image 1 already shows the correct NEW doors and handles, placed into the customer's real photo by our software. They are exactly what the customer bought.",
    "Your only job: make image 1 look like a real photograph taken after the installation. Blend the new doors into the room: natural light and soft shadows from the room, " +
      "a soft shadow under the doors and along the trim, crisp detail, and the same photo grain and sharpness as the rest of the photo.",
    `DO NOT CHANGE THE DOORS OR HANDLES. Keep exactly the same door design, the same number, shape and position of panels, the same grooves, glass and proportions, ` +
      "the same paint colour, the same handles in the same places with the same shape and finish. Do not add or remove anything. Do not move anything.",
    refs.style || refs.handle ? `${refs.style ? "Image 2 is the door" : ""}${refs.style && refs.handle ? " and image 3 is the handle" : refs.handle ? "Image 2 is the handle" : ""}, only to show fine detail. Do not redraw from them.` : "",
    "Keep everything else exactly as it is: walls, trim, floor, furniture, framing. No text, labels or watermarks. Return one image with the same framing as image 1.",
  ].filter(Boolean).join("\n");
}
/* the finder: several Google models in turn (the image model last: it is the
   one we know this key can use). Its answer is read whatever shape it comes in. */
const vision = async (key: string, img: Uint8Array) => {
  const tried: string[] = [];
  const models = [Deno.env.get("GEMINI_VISION_MODEL") ?? "", "gemini-3.8-flash", "gemini-3.6-flash",
    Deno.env.get("GEMINI_IMAGE_MODEL") ?? "gemini-3.1-flash-image"].filter((m, i, a) => m && a.indexOf(m) === i);
  for (const m of models) {
    const imageModel = /image/i.test(m);
    const gc: Record<string, unknown> = imageModel ? { responseModalities: ["TEXT"], temperature: 0 } : { responseMimeType: "application/json", temperature: 0 };
    const r = await call(`find the doors (${m})`, `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(m)}:generateContent`, {
      method: "POST", headers: { "x-goog-api-key": key, "Content-Type": "application/json" },
      body: JSON.stringify({ contents: [{ parts: [{ text: CORNERS_PROMPT }, { inline_data: { mime_type: mimeOf(img), data: b64(img) } }] }], generationConfig: gc }),
    }, 45_000).catch((e) => { tried.push(`${m}: ${(e as Error).message}`); return null; });
    if (!r) continue;
    const j = await r.json().catch(() => ({}));
    if (!r.ok) { tried.push(`${m}: Google said ${r.status} ${clean(j?.error?.message, 120)}`); continue; }
    const text = (j?.candidates?.[0]?.content?.parts ?? []).filter((p: { thought?: boolean }) => !p.thought).map((p: { text?: string }) => p.text ?? "").join("");
    console.log(`finder ${m} said: ${clean(text, 600)}`);
    const m1 = /\{[\s\S]*\}/.exec(text);
    try { const f = JSON.parse(m1 ? m1[0] : text); return { ...normCorners(f), model: m, raw: clean(text, 400) }; }
    catch { tried.push(`${m}: answer was not readable: ${clean(text, 120)}`); }
  }
  throw new Error(tried.join(" | ") || "the door finder did not answer");
};
/* {top_left:{x,y}} or {tl:[x,y]} -> {tl:[x,y], ...} */
function normCorners(f: Record<string, unknown>) {
  const pt = (...keys: string[]) => {
    for (const k of keys) {
      const v = f?.[k] as unknown;
      if (Array.isArray(v) && v.length >= 2) return [Number(v[0]), Number(v[1])];
      if (v && typeof v === "object" && "x" in (v as object)) return [Number((v as { x: unknown }).x), Number((v as { y: unknown }).y)];
    }
    return null;
  };
  const hs = Array.isArray(f?.handles) ? (f.handles as unknown[]).map((h) => Array.isArray(h) ? [Number(h[0]), Number(h[1])]
    : h && typeof h === "object" ? [Number((h as { x: unknown }).x), Number((h as { y: unknown }).y)] : null).filter(Boolean) : [];
  return { found: f?.found !== false, empty: !!f?.empty, leaves: Number(f?.leaves) || 0, handles: hs,
    tl: pt("top_left", "tl"), tr: pt("top_right", "tr"), br: pt("bottom_right", "br"), bl: pt("bottom_left", "bl") };
}
const temp = () => { const t = Number(Deno.env.get("GEMINI_TEMPERATURE") ?? "0.25"); return isFinite(t) && t >= 0 && t <= 2 ? t : 0.25; };   // 2.99.13: 0.25 keeps the handle the same in all 3
async function gemini(key: string, model: string, prompt: string, imgs: Uint8Array[], aspect: string, t?: number): Promise<Uint8Array> {
  const parts: unknown[] = [{ text: prompt }, ...imgs.map((u) => ({ inline_data: { mime_type: mimeOf(u), data: b64(u) } }))];
  const r = await call("google ai", `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`, {
    method: "POST", headers: { "x-goog-api-key": key, "Content-Type": "application/json" },
    // 2.99.8: a lower temperature keeps the AI closer to the door picture (GEMINI_TEMPERATURE to change it)
    body: JSON.stringify({ contents: [{ parts }], generationConfig: { responseModalities: ["IMAGE"], temperature: t ?? temp(),
      imageConfig: { aspectRatio: aspect, imageSize: "2K" } } }),
  }, AI_MS);
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(`Google said ${r.status}: ${clean(j?.error?.message, 200)}`);
  const out = (j?.candidates?.[0]?.content?.parts ?? []).filter((p: { thought?: boolean }) => !p.thought)
    .map((p: { inlineData?: { data?: string }; inline_data?: { data?: string } }) => (p.inlineData ?? p.inline_data)?.data).find(Boolean);
  if (!out) throw new Error(`Google made no picture (${clean(j?.candidates?.[0]?.finishReason, 40) || "no reason given"})`);
  return unb64(out);
}
async function openai(key: string, model: string, prompt: string, imgs: Uint8Array[], n: number, portrait: boolean): Promise<Uint8Array[]> {
  const r = await call("openai", "https://api.openai.com/v1/images/edits", {
    method: "POST", headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify({ model, prompt, n, quality: "medium", output_format: "jpeg", size: portrait ? "1024x1536" : "1536x1024",
      images: imgs.map((u) => ({ image_url: `data:${mimeOf(u)};base64,${b64(u)}` })) }),
  }, AI_MS);
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(`OpenAI said ${r.status}: ${clean(j?.error?.message, 200)}`);
  const out = (j?.data ?? []).map((d: { b64_json?: string }) => d.b64_json).filter(Boolean).map(unb64);
  if (!out.length) throw new Error("OpenAI made no picture");
  return out;
}
/* JPEG and PNG sizes, so the AI is asked for the photo's own shape */
function sizeOf(u: Uint8Array): { w: number; h: number } | null {
  if (u[0] === 0x89) return { w: (u[16] << 24 | u[17] << 16 | u[18] << 8 | u[19]) >>> 0, h: (u[20] << 24 | u[21] << 16 | u[22] << 8 | u[23]) >>> 0 };
  let i = 2;
  while (i + 9 < u.length) {
    if (u[i] !== 0xff) { i++; continue; }
    const m = u[i + 1], len = u[i + 2] << 8 | u[i + 3];
    if (m >= 0xc0 && m <= 0xcf && m !== 0xc4 && m !== 0xc8 && m !== 0xcc) return { h: u[i + 5] << 8 | u[i + 6], w: u[i + 7] << 8 | u[i + 8] };
    i += 2 + len;
  }
  return null;
}
/* EXIF orientation: phone photos are often stored sideways with a flag */
function rotated(u: Uint8Array): boolean {
  for (let i = 2; i + 12 < Math.min(u.length, 65536); i++) {
    if (u[i] === 0x01 && u[i + 1] === 0x12 && u[i + 2] === 0x00 && u[i + 3] === 0x03) { const v = u[i + 8] || u[i + 9]; return v >= 5 && v <= 8; }
    if (u[i] === 0x12 && u[i + 1] === 0x01 && u[i + 2] === 0x03 && u[i + 3] === 0x00) { const v = u[i + 8] || u[i + 9]; return v >= 5 && v <= 8; }
  }
  return false;
}
const ASPECTS: [string, number][] = [["1:1", 1], ["2:3", 2 / 3], ["3:2", 1.5], ["3:4", 0.75], ["4:3", 4 / 3], ["4:5", 0.8], ["5:4", 1.25], ["9:16", 0.5625], ["16:9", 16 / 9]];
const aspectOf = (r: number) => ASPECTS.reduce((a, b) => Math.abs(Math.log(b[1] / r)) < Math.abs(Math.log(a[1] / r)) ? b : a)[0];

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL") ?? "", anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    if (!url || !anon || !service) return json({ error: "This function cannot see the Supabase keys. Deploy it again." }, 500);
    const auth = req.headers.get("Authorization") ?? "";
    if (!auth) return json({ error: "Not signed in" }, 401);
    const asCaller = { apikey: anon, Authorization: auth };
    const asService = { apikey: service, Authorization: `Bearer ${service}` };
    let body: Record<string, unknown>;
    try { body = await req.json(); } catch { return json({ error: "Bad request" }, 400); }
    const action = String(body.action ?? "");

    const me = await call("who is calling", `${url}/auth/v1/user`, { headers: asCaller });
    const user = me.ok ? await me.json().catch(() => null) : null;
    if (!user?.id) return json({ error: "Not signed in" }, 401);
    const pr = await call("their role", `${url}/rest/v1/profiles?select=role&id=eq.${encodeURIComponent(user.id)}`, { headers: asCaller });
    const role = String(((pr.ok ? await pr.json().catch(() => []) : [])[0] ?? {}).role ?? "");
    const roles = (Deno.env.get("BEFORE_AFTER_ROLES") ?? "admin").split(/[\s,]+/).filter(Boolean);
    if (!roles.includes(role)) return json({ error: "Before And After is not turned on for your login yet" }, 403);

    // the job, read as the caller: a job they may not see is not there
    const id = String(body.job ?? "").trim();
    if (!id) return json({ error: "Which job?" }, 400);
    const got = await call("read the job", `${url}/rest/v1/jobs?select=id&id=eq.${encodeURIComponent(id)}`, { headers: asCaller });
    if (!got.ok || !(await got.json().catch(() => [])).length) return json({ error: "That job is not saved online yet" }, 404);
    const folder = id.replace(/[^\w-]/g, "");

    const sign = async (paths: string[]) => {
      const r = await call("links", `${url}/storage/v1/object/sign/${BUCKET}`, {
        method: "POST", headers: { ...asService, "Content-Type": "application/json" }, body: JSON.stringify({ expiresIn: 3600, paths }),
      });
      const list = r.ok ? await r.json().catch(() => []) : [];
      const out: Record<string, string> = {};
      (Array.isArray(list) ? list : []).forEach((x: { path?: string; signedURL?: string }) => {
        if (x.path && x.signedURL) out[x.path] = `${url}/storage/v1${x.signedURL.startsWith("/") ? "" : "/"}${x.signedURL}`;
      });
      return out;
    };

    if (action === "links") {
      const paths = (Array.isArray(body.paths) ? body.paths : []).map(String).filter((p) => p.startsWith(folder + "/") && !p.includes("..")).slice(0, 8);
      return json({ ok: true, links: paths.length ? await sign(paths) : {} });
    }
    const imgIn = (v: unknown, max = 12_000_000) => {   // a picture the app sends (base64 JPEG or PNG)
      const s = String(v ?? "").replace(/^data:image\/\w+;base64,/, "");
      if (!s || s.length > max || !/^[A-Za-z0-9+/]+=*$/.test(s)) return null;
      const u = unb64(s); return (u[0] === 0xff && u[1] === 0xd8) || u[0] === 0x89 ? u : null;
    };
    // 2.99.9: where the doors are in the photo (the app sends the photo as it shows it)
    if (action === "corners") {
      const key = Deno.env.get("GEMINI_API_KEY") ?? "";
      if (!key) return json({ error: "Add GEMINI_API_KEY in Supabase first", setup: true }, 400);
      const img = imgIn(body.image);
      if (!img) return json({ error: "No photo" }, 400);
      try { return json({ ok: true, found: await vision(key, img) }); }
      catch (e) { return json({ ok: true, found: { found: false }, note: "The door finder did not work: " + (e as Error).message }); }
    }
    if (action !== "photos" && action !== "make" && action !== "photo") return json({ error: "Unknown action" }, 400);

    // 2.99.6: a photo can also come straight from the phone (upload), so
    // CompanyCam is only needed when the rep picks one of its photos.
    const upload = action === "make" ? String(body.upload ?? "").replace(/^data:image\/\w+;base64,/, "") : "";
    const token = Deno.env.get("COMPANYCAM_TOKEN") ?? "";
    const made = action === "make" && !!body.before;   // 2.99.11: the app straightened the photo itself
    if (!token && !upload && !made) return json({ error: "CompanyCam is not set up (COMPANYCAM_TOKEN)" }, 400);
    const ccHead = { Authorization: `Bearer ${token}`, Accept: "application/json" };
    const ln = upload || made ? null : await call("our link", `${url}/rest/v1/companycam_projects?select=project_id&job_id=eq.${encodeURIComponent(id)}`, { headers: asService });
    const project = ln ? String(((ln.ok ? await ln.json().catch(() => []) : [])[0] ?? {}).project_id ?? "") : "";
    if (!project && action === "photos") return json({ ok: true, photos: [], total: 0, noProject: true });
    const composite = action === "make" ? imgIn(body.composite) : null, before1 = action === "make" ? imgIn(body.before) : null;
    if (!project && !upload && !made) return json({ error: "This job has no CompanyCam project yet. Use Take or upload a photo instead." }, 404);
    const uriOf = (p: { uris?: { type?: string; uri?: string; url?: string }[] }, t: string) => {
      const u = (p.uris ?? []).find((x) => x.type === t); return String(u?.uri ?? u?.url ?? "");
    };

    if (action === "photos") {
      const all: Record<string, unknown>[] = [];
      for (let page = 1; page <= 3; page++) {
        const r = await call(`photos ${page}`, `${CC}/projects/${encodeURIComponent(project)}/photos?per_page=100&page=${page}`, { headers: ccHead });
        if (!r.ok) return json({ error: `CompanyCam said ${r.status} when asked for the photos` }, 502);
        const rows = await r.json().catch(() => []);
        if (!Array.isArray(rows) || !rows.length) break;
        all.push(...rows);
        if (rows.length < 100) break;
      }
      // 2.99.6 (Andrew 11 Dec: "there aren't any photos"): every photo of the
      // project comes back, not only the ones named "Opening N". The app
      // matches the name to an opening, or the rep picks the opening.
      const photos = all.map((p) => p as { id: string; description?: string; captured_at?: number; uris?: { type?: string; uri?: string; url?: string }[] })
        .filter((p) => uriOf(p, "thumbnail") || uriOf(p, "web"))
        .sort((a, b) => Number(b.captured_at ?? 0) - Number(a.captured_at ?? 0))
        .slice(0, 120)
        .map((p) => ({ id: String(p.id), label: clean(String(p.description ?? "").replace(/<[^>]*>/g, " "), 120), at: p.captured_at ?? null, thumb: uriOf(p, "thumbnail") || uriOf(p, "web"), web: uriOf(p, "web") }));
      return json({ ok: true, photos, total: all.length });
    }

    // 2.99.9: the CompanyCam photo itself, so the app can work on it
    if (action === "photo") {
      const photoId = clean(body.photo, 40);
      if (!/^[\w-]+$/.test(photoId)) return json({ error: "Which photo?" }, 400);
      const pg = await call("the photo", `${CC}/photos/${encodeURIComponent(photoId)}`, { headers: ccHead });
      const ph = pg.ok ? await pg.json().catch(() => null) : null;
      if (!ph || String(ph.project_id) !== project) return json({ error: "That photo is not in this job's CompanyCam project" }, 404);
      const src = uriOf(ph, "original") || uriOf(ph, "web");
      if (!src) return json({ error: "CompanyCam has no file for that photo yet. Try again in a minute." }, 409);
      const fb = await call("photo file", src, {});
      const u = fb.ok ? new Uint8Array(await fb.arrayBuffer()) : null;
      if (!u || u.length > MAX_IN) return json({ error: "The photo could not be read from CompanyCam" }, 502);
      return json({ ok: true, image: b64(u), mime: mimeOf(u) });
    }

    const stamp = new Date().toISOString().replace(/[-:T]/g, "").slice(0, 14);
    const store = async (name: string, u: Uint8Array) => {
      const path = `${folder}/${stamp}-${name}.${mimeOf(u) === "image/png" ? "png" : mimeOf(u) === "image/webp" ? "webp" : "jpg"}`;
      const r = await call(`store ${name}`, `${url}/storage/v1/object/${BUCKET}/${path}`, {
        method: "POST", headers: { ...asService, "Content-Type": mimeOf(u), "x-upsert": "true" }, body: u,
      });
      if (!r.ok) throw new Error("The pictures could not be saved. Run before-after.sql in Supabase.");
      return path;
    };

    // 2.99.9: the app sends the straightened before and its exact after; the AI only relights it
    // 2.99.11: the app sends the straightened before and (when the doorway was found)
    // its layout guide; the AI edits the photo three times with the clear prompt
    if (made) {
      const bef = imgIn(body.before), guide = imgIn(body.composite);
      if (!bef) return json({ error: "The photo did not come through" }, 400);
      const key = Deno.env.get("GEMINI_API_KEY") ?? "";
      if (!key) return json({ error: "Add GEMINI_API_KEY in Supabase first", setup: true }, 400);
      const sent = (body.refImages ?? {}) as { style?: string; handle?: string; rose?: string };
      const st = imgIn(sent.style, 4_000_000), hd = imgIn(sent.handle, 4_000_000), ro = imgIn(sent.rose, 4_000_000);
      const lifeId = String(body.life ?? "");
      let life: Uint8Array | null = null;
      if (/^[\w~.-]+\.(jpe?g|png)$/i.test(lifeId)) {     // only our own grinyer.ca pictures
        const r = await call("door in a room", `https://static.wixstatic.com/media/${lifeId}/v1/fit/w_1280,h_1280,q_85/file.jpg`, {}).catch(() => null);
        life = r && r.ok ? new Uint8Array(await r.arrayBuffer()) : null;
      }
      const door = (body.door ?? {}) as Door;
      const refs = { guide: !!guide, slab: !!st, life: !!life, handle: !!hd, rose: !!(hd && ro), empty: !!body.empty };
      const pics: Record<string, Uint8Array | null> = { before: bef, guide, slab: st, life, handle: hd, rose: ro };
      const inputs = editKeys(door, refs).map((k) => pics[k] as Uint8Array);
      const prompt = editPrompt(door, refs);
      const gModel = Deno.env.get("GEMINI_IMAGE_MODEL") ?? "gemini-3.1-flash-image";
      const sz = sizeOf(bef), aspect = aspectOf(sz && sz.w && sz.h ? sz.w / sz.h : 0.75);
      const afters: Uint8Array[] = [], errors: string[] = [];
      const res = await Promise.allSettled([0, 1, 2].map(() => gemini(key, gModel, prompt, inputs, aspect, 0.3)));
      res.forEach((r) => r.status === "fulfilled" ? afters.push(r.value) : errors.push(String((r.reason as Error)?.message ?? r.reason)));
      if (!afters.length) return json({ error: errors[0] || "No pictures came back", prompt }, 502);
      const bPath = await store("before", bef);
      const aPaths: string[] = [];
      for (let i = 0; i < afters.length; i++) aPaths.push(await store(`after${i + 1}`, afters[i]));
      return json({ ok: true, provider: "google", model: gModel, straightened: !!body.straightened, note: errors.length ? errors[0] : "",
        errors, prompt, before: bPath, afters: aPaths, links: await sign([bPath, ...aPaths]), label: clean(body.label, 120) });
    }

    // ---- make (AI only, 2.99.5 to 2.99.8; used when the doors could not be found) ----
    const provider = (Deno.env.get("BEFORE_AFTER_AI") ?? "google").toLowerCase() === "openai" ? "openai" : "google";
    const key = Deno.env.get(provider === "openai" ? "OPENAI_API_KEY" : "GEMINI_API_KEY") ?? "";
    if (!key) return json({ error: provider === "openai" ? "Add OPENAI_API_KEY in Supabase first" : "Add GEMINI_API_KEY in Supabase first", setup: true }, 400);
    let before0: Uint8Array | null = null, photoLabel = clean(body.label, 120);
    if (upload) {                           // 2.99.6: taken or picked on the phone
      if (upload.length > 20_000_000 || !/^[A-Za-z0-9+/]+=*$/.test(upload)) return json({ error: "That photo is too big or not a picture" }, 400);
      const u = unb64(upload);
      if (!((u[0] === 0xff && u[1] === 0xd8) || u[0] === 0x89)) return json({ error: "That photo is not a JPEG or PNG" }, 400);
      before0 = u;
    } else {
      const photoId = clean(body.photo, 40);
      if (!/^[\w-]+$/.test(photoId)) return json({ error: "Which photo?" }, 400);
      const pg = await call("the photo", `${CC}/photos/${encodeURIComponent(photoId)}`, { headers: ccHead });
      const ph = pg.ok ? await pg.json().catch(() => null) : null;
      if (!ph || String(ph.project_id) !== project) return json({ error: "That photo is not in this job's CompanyCam project" }, 404);
      photoLabel = photoLabel || clean(String(ph.description ?? "").replace(/<[^>]*>/g, " "), 120);
      const src = uriOf(ph, "original") || uriOf(ph, "web");
      if (!src) return json({ error: "CompanyCam has no file for that photo yet. Try again in a minute." }, 409);
      const fb = await call("photo file", src, {});
      before0 = fb.ok ? new Uint8Array(await fb.arrayBuffer()) : null;
      if (!before0 || before0.length > MAX_IN) return json({ error: "The photo could not be read from CompanyCam" }, 502);
    }
    if (!before0) return json({ error: "No photo" }, 400);

    const origin = (Deno.env.get("APP_ORIGIN") ?? "https://measurement.gidc.ca").replace(/\/+$/, "");
    const ref = async (f: unknown) => {
      const name = String(f ?? "");
      if (!/^[\w.-]+\.(jpg|png)$/i.test(name)) return null;
      const r = await call(`picture ${name}`, `${origin}/${name}`, {});
      return r.ok ? new Uint8Array(await r.arrayBuffer()) : null;
    };
    const refs = (body.refs ?? {}) as { style?: string; handle?: string; rose?: string };
    const sent = (body.refImages ?? {}) as { style?: string; handle?: string; rose?: string };
    const given = (v: unknown) => {      // the app sends the pictures it has; a link is the fallback
      const s = String(v ?? "").replace(/^data:image\/\w+;base64,/, "");
      if (!s || s.length > 4_000_000 || !/^[A-Za-z0-9+/]+=*$/.test(s)) return null;
      const u = unb64(s); return (u[0] === 0xff && u[1] === 0xd8) || u[0] === 0x89 ? u : null;
    };
    const [styleImg, handleImg, roseImg0] = await Promise.all([given(sent.style) ?? ref(refs.style), given(sent.handle) ?? ref(refs.handle),
      given(sent.rose) ?? ref(refs.rose)]);
    const roseImg = handleImg ? roseImg0 : null;
    const door = (body.door ?? {}) as Door;
    const prompt = afterPrompt(door, { style: !!styleImg, handle: !!handleImg, rose: !!roseImg });

    const sz = sizeOf(before0), side = sz && rotated(before0) ? { w: sz.h, h: sz.w } : sz;
    const ratio = side && side.w && side.h ? side.w / side.h : 0.75;
    const aspect = aspectOf(ratio), portrait = ratio < 1;
    const gModel = Deno.env.get("GEMINI_IMAGE_MODEL") ?? "gemini-3.1-flash-image";
    const oModel = Deno.env.get("OPENAI_IMAGE_MODEL") ?? "gpt-image-2";

    let before = before0, straightened = false, note = "";
    if (body.straighten !== false) {
      try {
        before = provider === "openai" ? (await openai(key, oModel, STRAIGHT_PROMPT, [before0], 1, portrait))[0]
                                       : await gemini(key, gModel, STRAIGHT_PROMPT, [before0], aspect);
        straightened = true;
      } catch (e) { note = "Could not straighten the photo, the original is used: " + (e as Error).message; before = before0; }
    }
    const inputs = [before, ...(styleImg ? [styleImg] : []), ...(handleImg ? [handleImg] : []), ...(roseImg ? [roseImg] : [])];
    let afters: Uint8Array[] = [];
    const errors: string[] = [];
    if (provider === "openai") {
      try { afters = await openai(key, oModel, prompt, inputs, 3, portrait); } catch (e) { errors.push((e as Error).message); }
    } else {
      const res = await Promise.allSettled([0, 1, 2].map(() => gemini(key, gModel, prompt, inputs, aspect)));
      res.forEach((r) => r.status === "fulfilled" ? afters.push(r.value) : errors.push(String((r.reason as Error)?.message ?? r.reason)));
    }
    if (!afters.length) return json({ error: errors[0] || "No pictures came back", prompt }, 502);

    const bPath = await store("before", before);
    const aPaths: string[] = [];
    for (let i = 0; i < afters.length; i++) aPaths.push(await store(`after${i + 1}`, afters[i]));
    const links = await sign([bPath, ...aPaths]);
    return json({ ok: true, provider, model: provider === "openai" ? oModel : gModel, straightened, note, errors,
      before: bPath, afters: aPaths, links, label: photoLabel });
  } catch (e) {
    console.log("failed: " + ((e as Error)?.message ?? e));
    return json({ error: "Before And After failed: " + ((e as Error)?.message ?? e) }, 502);
  }
});
