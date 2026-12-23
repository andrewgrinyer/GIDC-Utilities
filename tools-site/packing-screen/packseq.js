/* GIDC Packing screen: the packing sequence (Tools 3.30, 18 Dec 2026)
 *
 * COPIED WORD FOR WORD from the dealer portal (dealer-portal/index.html,
 * portal 2.31), so the screen and the printed packing list put the doors
 * in exactly the same order. If the portal's packing rules change, copy
 * them here again; tests/packing-sequence.js checks the two agree.
 *
 * Two changes only: paintOf always gets the order passed in (the portal
 * falls back to the order on screen, which this page does not have), and
 * packSequence tags each row with its order id and line (orderId, line).
 */
(function(){
'use strict';
const num = v => { const n = parseFloat(v); return isFinite(n) ? n : 0; };
const r4  = n => Math.round(n * 10000) / 10000;
const doorsFor = r => Math.max(1, parseInt(r.qty,10) || 1);
/* Height off a blank, by family. The bypass figure was 3.35, carried over
   from the packing sequencer, and is 2.5. The sequencer still says 3.35 and
   wants the same correction. */
const BYPASS_DEDUCT   = 2.5;
const BIFOLD_DEDUCT   = 1.5;    // plain and GDL bifolds
const PREMIUM_DEDUCT  = 2.5;    // premium bifolds and pivots
const BIFOLD_PIVOT_DEDUCT = BIFOLD_DEDUCT;   // kept for the legend
/* Width off a bifold, premium bifold or pivot, by how many leaves it has. */
const LEAF_W_SINGLE = 0.5;
const LEAF_W_DOUBLE = 0.75;
const leafWidthCut = r => doorsFor(r) > 1 ? LEAF_W_DOUBLE : LEAF_W_SINGLE;
const PANEL_DEDUCT = {
  "bypass":           {w: null,     h: BYPASS_DEDUCT},
  "gdl bypass":       {w: null,     h: BYPASS_DEDUCT},
  "bifold":           {w: "leaves", h: BIFOLD_DEDUCT},
  "gdl bifold":       {w: "leaves", h: BIFOLD_DEDUCT},
  "double bifold":    {w: "leaves", h: BIFOLD_DEDUCT},
  "premium bifold":   {w: "leaves", h: PREMIUM_DEDUCT},
  /* THE PIVOTS TAKE THE SAME WIDTH CUT AS THE BIFOLDS
   *
   * Andrew, 7 Oct: three quarters off a double pivot, then half an inch off
   * a single. So both pivots come off the opening the way a bifold does,
   * half on one door and three quarters on each of a pair.
   *
   * The figures are written out per type rather than taken from the leaf
   * count, because each pivot type is one fixed quantity. A double pivot
   * with its quantity mis-set to one still takes three quarters, which is
   * what a double pivot takes.
   *
   * This replaces the 1 Oct reading, where both pivots took nothing because
   * a pivot "has to be the size requested". That turns out to describe which
   * sizes a pivot can be ordered in rather than what comes off the blank. */
  "single pivot":     {w: LEAF_W_SINGLE,  h: PREMIUM_DEDUCT},
  "double pivot":     {w: LEAF_W_DOUBLE,  h: PREMIUM_DEDUCT},
  "pocket":           {w: null,     h: null},
  "barn":             "measured"
};
/* Overlap only means something where panels run past one another. */
const OVERLAPS = /bypass/i;

function panelDeduct(r){
  const dt = lc(r.doorType);
  if(isSwing(dt)) return null;                       // nothing to show at all
  const spec = PANEL_DEDUCT[dt];
  if(spec === "measured"){
    const w = (r.stdW != null && num(r.width))  ? r4(r.stdW - num(r.width))  : null;
    const hh = (r.stdH != null && num(r.height)) ? r4(r.stdH - num(r.height)) : null;
    return {w: w, h: hh, measured: true};
  }
  if(!spec) return {w: null, h: null};
  /* "leaves" means the width comes off by how many leaves the line has: half
     an inch on a single, three quarters on a double. */
  const pick = v => v === "leaves" ? leafWidthCut(r) : (v === "ask" ? null : v);
  return {w: pick(spec.w), h: pick(spec.h),
          askW: spec.w === "ask", askH: spec.h === "ask"};
}
const STD_W = [12,14,16,18,20,22,24,26,28,30,32,34,36];
function bypassPanelW(full, panels){
  if(!full || !panels) return full;
  const need = full / panels;
  for(let i = 0; i < STD_W.length; i++) if(STD_W[i] >= need - 1e-6) return STD_W[i];
  return STD_W[STD_W.length - 1];        // opening is wider than anything we stock
}
function panelPlan(r){
  const dt = String(r.doorType || ""), q = doorsFor(r), full = num(r.width);
  const bifold = /bifold/i.test(dt), dblSwing = /double\s*swing|french/i.test(dt),
        bypass = /bypass/i.test(dt), pocket = /pocket/i.test(dt),
        pivot  = /pivot/i.test(dt),  barn = /barn/i.test(dt);

  /* A swing door is ordered one door at a time, the way the Proliner records
     it, so its panel is the width as it stands. Everything else is ordered by
     the opening, so those divide it between their panels. Halving a double
     swing here was making a pair of 18" doors read as 9" panels, and that
     wrong figure was what demanded a re stile. */
  let width = full, panels = q, label = "";
  if(isSwing(dt))     { width = full;   panels = q;
                        label = dblSwing && q > 1 ? "A active, P passive" : ""; }
  else if(bifold && q <= 1){ width = full;   panels = 2;   label = "a/b"; }
  else if(bifold)     { width = full/q; panels = 2*q; label = "a/b, c/d"; }
  else if(bypass && q > 1)  { width = bypassPanelW(full, q); panels = q; label = "A, B, C"; }
  else if((pocket || barn) && q > 1){ width = full; panels = q; label = "A, B"; }
  else if(pivot && q > 1)   { width = full/q; panels = q; label = "A, B"; }
  else if(q > 1)            { width = full/q; panels = q; label = "A, B"; }

  /* the deduction now comes from the table, separately on each axis */
  const dd = panelDeduct(r);
  const deductH = dd && dd.h != null ? dd.h : 0;
  const deductW = dd && dd.w != null ? dd.w : 0;
  const deduct = deductH;                      // kept: callers that want height
  const height = num(r.height) ? r4(num(r.height) - deductH) : null;
  if(deductW) width = r4(width - deductW);
  /* What the blanks give you over and above the opening, shared out across
     the joints: three doors have two joints, so 0.5" spare shows as 0.25" at
     each. A negative figure means they do not reach across at all, and there
     is then no joint to share anything over, so it stays as the total. */
  const spare = (bypass && q > 1 && full) ? r4(width * q - full) : null;
  const overlap = spare == null ? null : (spare < 0 ? spare : r4(spare / (q - 1)));
  const joints  = spare == null ? null : q - 1;
  return {width: full ? r4(width) : null, height: height, panels: panels,
          deduct: deduct, deductW: dd && dd.w, deductH: dd && dd.h,
          askW: !!(dd && dd.askW), askH: !!(dd && dd.askH),
          measured: !!(dd && dd.measured), none: dd === null,
          label: label, overlap: overlap, spare: spare, joints: joints};
}
const lc = s => String(s == null ? "" : s).toLowerCase().replace(/\s+/g," ").trim();
const CUSTOM_PAINT = "Custom";
const isCustomPaint = v => lc(v) === "custom";
function customPaint(o){
  const c = (o && o.form && o.form.custom) || {};
  const code = String(c.code || "").trim(), name = String(c.name || "").trim();
  return (code + " " + name).trim();
}
function paintOf(r, o){
  if(!isCustomPaint(r.paintColour)) return r.paintColour;
  return customPaint(o) || CUSTOM_PAINT;
}
const CUSTOM_STYLE = "Custom";
const isCustomStyle = v => lc(v) === "custom";
const customStyleName = r => String((r && r.customStyle) || "").trim();
function styleOf(r){
  if(!r) return "";
  if(!isCustomStyle(r.doorStyle)) return r.doorStyle || "";
  const n = customStyleName(r);
  return n ? CUSTOM_STYLE + ": " + n : CUSTOM_STYLE;
}
const SWING_TYPES = ["single swing","double swing dummy","double swing ast"];
const isSwing = t => SWING_TYPES.indexOf(lc(t)) !== -1 || /swing/i.test(String(t||""));
const PACK_BANDS = [
  {i:0, label:"90-96",      test: h => h >= 90},
  {i:1, label:"84-90",      test: h => h > 84},
  {i:2, label:"84 & under", test: () => true}
];
const PACK_LETTERS = "ABCDEFGHIJ";
const PACK_PAIRS = ["a/b","c/d","e/f","g/h","i/j","k/l"];

/* the finished height, which is not the opening: a bypass loses 3.35
   and a bifold or pivot 1.5. The portal has its own deduction table and
   it is the one used, so the packing list and the order form can never
   disagree about the same door. */
function packHeight(r){
  const p = panelPlan(r);
  return p.height != null ? p.height : num(r.height);
}
/* line is the door's place on its order, counted from 0. A door typed in
   by hand carries no opening number, and the order screen and the order
   form both call it by its line number instead, so the packing list does
   the same rather than printing it with no number at all. */
function packPanels(r, order, line){
  const dt = String(r.doorType || ""), q = doorsFor(r);
  const plan = panelPlan(r);
  const w = plan.width != null ? plan.width : num(r.width);
  const open = r.opening || r.xmlOpen || String(line + 1);
  const core = /hollow/i.test(String(r.productType || "")) ? "HC" : "SC";
  const base = {
    customer: (order.order_ref || order.customer_name || "").trim(),
    opening: open, location: r.location || "", dtype: dt,
    style: styleOf(r), product: r.productType || "",
    paint: paintOf(r, order) || "", core: core,
    height: packHeight(r), width: w,
    openW: num(r.width), lineNo: line   /* for the bifold track lines */
  };
  const mk = (width, label, panels) => Object.assign({}, base,
    {width: width, label: label, panels: panels, openLabel: String(open) + label});
  const bifold = /bifold/i.test(dt), dblSwing = /double\s*swing|french/i.test(dt);
  /* 2.21.2: a line split inside its opening keeps its own letters */
  if(Array.isArray(r.leaves) && r.leaves.length === q)
    return r.leaves.map(l => mk(w, l, bifold ? 2 : 1));
  if(bifold && q <= 1) return [mk(w, "a/b", 2)];
  if(bifold) return Array.from({length:q}, (_,k) => mk(w, PACK_PAIRS[k] || ("(" + (k+1) + ")"), 2));
  if(dblSwing && q > 1) return Array.from({length:q}, (_,k) => mk(w, ["A","P"][k] || PACK_LETTERS[k], 1));
  if(q > 1) return Array.from({length:q}, (_,k) => mk(w, PACK_LETTERS[k] || ("#" + (k+1)), 1));
  return [mk(w, "", 1)];
}

/* Andrew 23 Dec: bifold tracks go on the skid LAST, after every door, one
   line per track sticker: a single bifold has one (2AB), a double two (2AB,
   2CD). Premium bifolds the same. Each track goes on the skid that carries
   its own doors. Width is the opening width. */
function packTracks(seq){
  const groups = [], at = {};
  seq.forEach(r => {
    if(!/bifold/i.test(String(r.dtype || ""))) return;
    const k = (r.orderId != null ? r.orderId : r.customer) + "|" + r.lineNo;
    if(!at[k]){ at[k] = {first: r, rows: []}; groups.push(at[k]); }
    at[k].rows.push(r);
  });
  groups.sort((a, c) => String(a.first.customer).localeCompare(String(c.first.customer)) ||
                        (Number(a.first.opening) - Number(c.first.opening)) ||
                        String(a.first.opening).localeCompare(String(c.first.opening)));
  const out = [];
  groups.forEach(g => {
    const rs = g.rows.slice().sort((a, c) => String(a.label).localeCompare(String(c.label)));
    rs.forEach((r, k) => {
      const letters = String(r.label || "").replace(/[^a-z]/gi, "").toUpperCase() || "AB";
      out.push({track: true, n: k + 1, of: rs.length, customer: r.customer, opening: r.opening, location: r.location,
        dtype: (rs.length > 1 ? "Double" : "Single") + " Bifold Track", style: "", product: "", core: "", paint: "",
        height: "", hband: "Bifold Tracks \u00b7 go on last", width: r.openW || "", panels: 1,
        trackOf: "Track " + (k + 1) + " of " + rs.length, label: "T" + letters, openLabel: String(r.opening) + letters,
        orderId: r.orderId, line: r.line, lineNo: r.lineNo, note: ""});
    });
  });
  out.forEach((r, i) => { r.pack = seq.length + i + 1; });
  return out;
}

function packSequence(orders){
  let rows = [];
  orders.forEach(o => {
    ((o.form && o.form.rows) || []).forEach((r, i) => {
      packPanels(r, o, i).forEach(p => {
        p.orderId = o.id; p.line = i;   /* the Packing screen's own: which order and line */
        const b = PACK_BANDS.find(x => x.test(p.height)) || PACK_BANDS[2];
        p.bandIdx = b.i; p.hband = b.label;
        rows.push(p);
      });
    });
  });
  const out = [];
  PACK_BANDS.forEach(b => {
    const band = rows.filter(r => r.bandIdx === b.i);
    if(!band.length) return;
    const widths = [...new Set(band.map(r => r.width))].sort((a, c) => c - a);
    widths.forEach(W => {
      const wg = band.filter(r => r.width === W);
      const sc = wg.filter(r => r.core === "SC");
      const hc = wg.filter(r => r.core !== "SC");
      const key = (a, c) => String(a.customer).localeCompare(String(c.customer)) ||
                            (Number(a.opening) - Number(c.opening)) ||
                            String(a.label).localeCompare(String(c.label));
      sc.sort(key); hc.sort(key);
      let grp;
      if(!sc.length) grp = hc;
      else {
        const top = sc[sc.length - 1], bottom = sc.slice(0, sc.length - 1);
        bottom.forEach(r => { r.scPos = "bottom"; });
        top.scPos = "top";
        grp = bottom.concat(hc, [top]);
      }
      grp.forEach(r => { r.w = W; });
      out.push.apply(out, grp);
    });
  });
  let prevBand = null, prevW = null, widx = 0;
  out.forEach((r, i) => {
    const newLayer = r.bandIdx !== prevBand;
    if(r.w !== prevW || newLayer){ widx++; prevW = r.w; }
    r.layer = newLayer;
    prevBand = r.bandIdx;
    r.note = r.scPos === "top" ? "SC to top of width"
           : r.scPos === "bottom" ? "SC to bottom of width" : "";
    r.pack = i + 1;
  });
  return out;
}
window.GidcPackSeq = { packSequence: packSequence, packPanels: packPanels, panelPlan: panelPlan, packTracks: packTracks };
})();
