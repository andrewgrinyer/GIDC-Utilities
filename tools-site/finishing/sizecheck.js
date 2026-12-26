/* =====================================================================
   GIDC Finishing · the size check at Initial Sand (26 Dec 2026)

   Andrew, 26 Dec 2026: after the initial sand, before any paint is spent:
     Every door but single and double swing: height, width, is there a bore
     hole, and with a bore the bore height (door bottom to the BOTTOM edge of
     the 2 1/8" hole) and the backset (door edge to the near edge). Each must
     be within 1/8" of the drawing.
     Every swing door: the hinge pocket engraving (first 3 letters of the
     customer's last name and the door number, the same on A and P), Yes/No.
     Double swing passive with a T astragal: installed, flush bolt machined
     out, and the width of the T astragal stem against the Prodim drawing.
     A flat astragal: installed only.
     Off (or a wrong Yes/No): Measure Again first; still off: Quality Hold
     (it cannot be primed) and an email to Brendan, Nathan and Andrew.
     Valance, bump stops, floor strip: the size shows with Yes or No (Andrew
     26 Dec: try it this way first). No twice: back to Cutting as a remake.

   NEVER SHOW A REQUIRED SIZE BEFORE IT IS MEASURED (Andrew 26 Dec: "It will
   give the user ability to skip the measurement step"). No drawing values in
   the boxes, no numbers on the drawings, a plain keypad for the inches. A
   first miss only says it does not match; the drawing size shows only once
   it was measured twice and is still off, beside Quality Hold.

   Layout (Andrew 26 Dec): measurements across the top, the entry on the left
   half, the drawing on the right half, drawn to true scale.

   window.GidcSizeCheck.door(d, ctx) and .trim(t, ctx).
     d: a door from the Finishing page (order, line, panel, label, seq).
     t: a trim piece { order, line, part, name, len, label, code }.
     ctx: { rpc, api, F, D, done(result), cancel() }.
   ===================================================================== */
(function(){
'use strict';
var TOL = 0.125 + 1e-6;
var SWING = [1, 2, 7, 8], DOUBLE = [2, 7, 8], BIFOLD = [3, 11], PIVOT = [9, 10], BYPASS = [4];
var BORE_R = 1.0625, BORE_UP = 36, BORE_IN = 2.375;
/* inches the shop way, one quote mark: 35 3/4" */
function inch(ctx, v){ var s = String(ctx.F(v)); return /"$/.test(s) ? s : s + '"'; }
function inList(a, v){ return a.indexOf(v) !== -1; }
function esc(s){ return String(s == null ? '' : s).replace(/[&<>"]/g, function(c){ return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]; }); }

var css = '' +
'.szc{position:fixed;inset:0;background:rgba(15,23,42,.6);display:flex;align-items:center;justify-content:center;z-index:60}' +
'.szc *{box-sizing:border-box}' +
'.szc .cd{background:#fff;border-radius:16px;width:min(1160px,98vw);height:min(800px,96vh);display:flex;flex-direction:column;padding:14px 16px;gap:10px;font-family:inherit}' +
'.szc .hd{display:flex;align-items:center;gap:14px}' +
'.szc .hd .no{font-size:32px;font-weight:800;background:#111;color:#fff;border-radius:10px;padding:2px 14px}' +
'.szc .hd .t{font-size:21px;font-weight:800}.szc .hd .s{color:#555;font-size:15px}' +
'.szc .hd .tag{margin-left:auto;background:#dcfce7;color:#166534;font-weight:800;border-radius:10px;padding:8px 12px;font-size:15px;white-space:nowrap}' +
'.szc .hd .tag.red{background:#fee2e2;color:#991b1b}' +
'.szc .chips{display:flex;gap:8px}' +
'.szc .chip{flex:1;border:2px solid #cfd6df;border-radius:12px;padding:8px 10px;min-width:0;position:relative;cursor:pointer}' +
'.szc .chip b{display:block;font-size:14.5px;padding-right:26px}.szc .chip span{display:block;font-size:12.5px;color:#555;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}' +
'.szc .chip i{display:block;font-style:normal;font-size:24px;font-weight:800;margin-top:2px}.szc .chip i.e{color:#94a3b8;font-size:16px;font-weight:500;padding:5px 0}' +
'.szc .chip.on{border-color:#2563eb;background:#eff6ff;box-shadow:0 0 0 3px #bfdbfe}' +
'.szc .chip.ok{border-color:#16a34a;background:#f0fdf4}.szc .chip.bad{border-color:#dc2626;background:#fef2f2}.szc .chip.bad i{color:#b91c1c}' +
'.szc .chip.off{opacity:.4;cursor:default}' +
'.szc .chip em{position:absolute;top:8px;right:8px;width:24px;height:24px;border-radius:7px;color:#fff;font-style:normal;text-align:center;line-height:24px;font-weight:800}' +
'.szc .chip.ok em{background:#16a34a}.szc .chip.bad em{background:#dc2626}' +
'.szc .split{flex:1;display:flex;gap:16px;min-height:0}' +
'.szc .half{flex:1;display:flex;flex-direction:column;gap:8px;min-width:0}' +
'.szc .draw{flex:1;border:1px solid #d5dbe3;border-radius:12px;background:#fbfcfe;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:6px;min-height:0;overflow:hidden}' +
'.szc .draw svg{max-width:100%;max-height:calc(100% - 40px)}' +
'.szc .dcap{font-size:17px;font-weight:800;text-align:center;padding:0 10px}' +
'.szc .show{font-size:46px;font-weight:800;text-align:right;background:#f1f5f9;border-radius:12px;padding:2px 14px;min-height:64px;white-space:nowrap;overflow:hidden}' +
'.szc .show small{font-size:17px;color:#555;font-weight:600;margin-right:10px}.szc .show .pl{color:#94a3b8;font-size:34px}' +
'.szc .lab{font-size:12.5px;font-weight:800;color:#555;text-transform:uppercase;letter-spacing:.06em}' +
'.szc .kp{display:grid;grid-template-columns:repeat(5,1fr);gap:7px}' +
'.szc .kp button,.szc .fr button,.szc .big button{border:1px solid #cfd6df;border-radius:11px;background:#fafafc;font-size:26px;font-weight:700;text-align:center;padding:12px 0;cursor:pointer;font-family:inherit;color:#111}' +
'.szc .kp button.x{font-size:17px;padding:16px 0;background:#eef2f7}' +
'.szc .fr{display:grid;grid-template-columns:repeat(4,1fr);gap:7px}.szc .fr.three{grid-template-columns:repeat(3,1fr)}' +
'.szc .fr small{font-size:13px;color:#64748b;margin-left:4px;font-weight:500}' +
'.szc button.sel{background:#2563eb;border-color:#2563eb;color:#fff}' +
'.szc .big{display:grid;grid-template-columns:1fr 1fr;gap:12px;margin-top:6px}.szc .big button{font-size:30px;padding:26px 0;font-weight:800}' +
'.szc .big button.y{border:3px solid #16a34a;color:#166534}.szc .big button.n{border:3px solid #dc2626;color:#991b1b}' +
'.szc .say{font-size:22px;font-weight:800;margin-top:8px}.szc .say2{font-size:16px;color:#333;line-height:1.45}' +
'.szc .eng{font-size:96px;font-weight:800;letter-spacing:.06em;border:5px dashed #111;border-radius:18px;padding:12px 40px;text-align:center;margin:10px auto}' +
'.szc .warn{background:#fee2e2;border:2px solid #dc2626;border-radius:12px;padding:10px 14px;color:#991b1b;font-weight:700;font-size:15.5px}' +
'.szc .warn b{font-size:18px;display:block;margin-bottom:2px}' +
'.szc .foot{display:flex;gap:10px;align-items:center}.szc .foot .note{flex:1;font-size:14px;color:#555}' +
'.szc .btn{border:0;border-radius:12px;padding:15px 22px;font-weight:800;font-size:18px;background:#e5e7eb;cursor:pointer;font-family:inherit;color:#111}' +
'.szc .btn.go{background:#16a34a;color:#fff}.szc .btn.red{background:#dc2626;color:#fff}.szc .btn:disabled{background:#cbd5e1;color:#fff;cursor:default}';
function addCss(){ if (document.getElementById('szc-css')) return; var s = document.createElement('style'); s.id = 'szc-css'; s.textContent = css; document.head.appendChild(s); }

/* ---------- what the drawing says ------------------------------------------ */
function finger(l){ return l.handle_type_id === 6 || /finger pull round/i.test(l.handle_type || '') || l.handle_type_id === 7 || /finger pull square/i.test(l.handle_type || ''); }
function sizeFor(d, D){
  var l = d.line, t = l.type_id;
  if (inList(BIFOLD, t)) {
    var b = D && D.bifoldFromLine ? D.bifoldFromLine(l) : null;
    if (b) return { w: b.panelW[Math.min(d.seq || 0, b.panelW.length - 1)], h: b.height };
    if (l.cut_w > 0) return { w: l.cut_w, h: l.cut_h };
  }
  if (inList(PIVOT, t)) return { w: l.resized_w > 0 ? l.resized_w : l.order_w, h: l.resized_h > 0 ? l.resized_h : l.order_h };
  return { w: l.cut_w > 0 ? l.cut_w : l.order_w, h: l.cut_h > 0 ? l.cut_h : l.order_h };
}
/* which edge the bore is on (Andrew 18 Dec: A left, B right, C left, D right; 3 doors: A left, C right, middle none) */
function boreFor(d, facts){
  var l = d.line, n = (l.panels || []).length || l.qty || 2, i = d.seq || 0;
  if (!inList(BYPASS, l.type_id) || !finger(l)) return null;
  if (facts && facts.bore_removal) return null;          // Remove Handle Bore was asked on Cutting
  var middle = n === 3 && i === 1;
  if (middle) return facts && facts.mid_pulls ? 'both' : null;
  return (n === 3 ? i === 0 : i % 2 === 0) ? 'left' : 'right';
}
/* hinge pocket engraving (Andrew 26 Dec): first 3 letters of the customer's
   last name and the door number, same on A and P; dealer code left off (CDC Sheehy = SHE) */
function engraving(o, l){
  var last = String(o.client || '').split(',')[0].trim();
  last = last.replace(/^[A-Z]{2,4}\s+(?=\S)/, '');
  var three = last.replace(/[^A-Za-z]/g, '').slice(0, 3).toUpperCase();
  return (three || '???') + ' ' + String(l.opening || '').replace(/[^0-9A-Za-z]/g, '');
}
function astragalWanted(d){
  var l = d.line;
  if (!inList(DOUBLE, l.type_id) || d.panel.active) return false;
  if (/no\s*ast/i.test(l.note || '')) return false;
  return l.type_id === 8 || (l.type_id === 2 && !!l.astragal);
}

/* the T astragal size on the Prodim drawing (the same PDFs the Cutting screen shows) */
var pdfReady = null;
function loadPdfJs(){
  if (window.pdfjsLib) return Promise.resolve();
  if (pdfReady) return pdfReady;
  pdfReady = new Promise(function(ok, bad){
    var s = document.createElement('script'); s.src = '/cutting/pdfjs-3.11.174.min.js';
    s.onload = function(){ try { pdfjsLib.GlobalWorkerOptions.workerSrc = '/cutting/pdfjs-worker-3.11.174.min.js'; } catch (e) {} ok(); };
    s.onerror = function(){ pdfReady = null; bad(new Error('Could not load the PDF reader')); };
    document.head.appendChild(s);
  });
  return pdfReady;
}
function astragalFromPdf(ctx, d, facts){
  var o = d.order, l = d.line, files = (facts && facts.files) || [], path = null, sha = '';
  var a = o.access_order_id + '/' + l.opening + '.pdf', b = o.access_order_id + '/' + String(l.opening).toUpperCase() + '.pdf';
  files.forEach(function(f){ if (f.path === a || f.path === b) { path = f.path; sha = f.sha || ''; } });
  if (!path) return Promise.resolve(null);
  return loadPdfJs().then(function(){
    return ctx.api('/storage/v1/object/authenticated/cut-drawings/' + path.split('/').map(encodeURIComponent).join('/') + '?v=' + encodeURIComponent(sha), { cache: 'no-store' });
  }).then(function(r){ if (!r.ok) throw new Error('no drawing'); return r.arrayBuffer(); })
    .then(function(buf){ return pdfjsLib.getDocument({ data: buf }).promise; })
    .then(function(doc){
      var ps = []; for (var i = 1; i <= doc.numPages; i++) ps.push(i);
      return Promise.all(ps.map(function(i){ return doc.getPage(i).then(function(pg){ return pg.getTextContent(); }).then(function(tc){ return tc.items.map(function(t){ return t.str; }).join(' '); }); }));
    }).then(function(texts){
      var ast = null;
      texts.forEach(function(t){ var m = /Astragal:\s*(-?\d+(?:\.\d+)?)/i.exec(t); if (m) { var v = parseFloat(m[1]); if (ast == null || v > ast) ast = v; } });
      return ast;
    }).catch(function(){ return null; });
}

/* ---------- drawings (true scale, never a required number) ----------------- */
function svgOpen(w, h){ return '<svg viewBox="0 0 ' + w + ' ' + h + '" width="' + w + '" height="' + h + '" font-family="Segoe UI,Arial" font-weight="800">'; }
function doorShape(which, W, H, col){
  W = W > 0 ? W : 30; H = H > 0 ? H : 80;
  var c = col || '#2563eb', k = Math.min(320 / H, 260 / W), w = W * k, h = H * k, x = 230 - w / 2, y = 20;
  var o = svgOpen(460, 420) + '<rect x="' + x + '" y="' + y + '" width="' + w + '" height="' + h + '" fill="#fff" stroke="#111" stroke-width="4"/>';
  if (which === 'w') o += '<line x1="' + x + '" y1="' + (h + 42) + '" x2="' + (x + w) + '" y2="' + (h + 42) + '" stroke="' + c + '" stroke-width="5"/>' +
    '<path d="M' + x + ' ' + (h + 42) + ' l14 -9 v18z M' + (x + w) + ' ' + (h + 42) + ' l-14 -9 v18z" fill="' + c + '"/>';
  else if (which === 'h') o += '<line x1="' + (x - 26) + '" y1="' + y + '" x2="' + (x - 26) + '" y2="' + (y + h) + '" stroke="' + c + '" stroke-width="5"/>' +
    '<path d="M' + (x - 26) + ' ' + y + ' l-9 14 h18z M' + (x - 26) + ' ' + (y + h) + ' l-9 -14 h18z" fill="' + c + '"/>';
  return o + '</svg>';
}
function doorWithNumber(which, W, H, txt){
  var s = doorShape(which, W, H, '#dc2626');
  var k = Math.min(320 / (H || 80), 260 / (W || 30)), h = (H || 80) * k, x = 230 - (W || 30) * k / 2;
  var t = which === 'w' ? '<text x="230" y="' + (h + 90) + '" text-anchor="middle" font-size="40" fill="#dc2626">' + esc(txt) + '</text>'
                        : '<text x="' + (x - 40) + '" y="190" text-anchor="end" font-size="36" fill="#dc2626">' + esc(txt) + '</text>';
  return s.replace('</svg>', t + '</svg>');
}
/* bore height: the whole door to scale, and a zoomed in view: the arrow runs from
   the BOTTOM of the hole down to the bottom of the door (Andrew 26 Dec) */
function boreHeightSvg(W, H){
  W = W > 0 ? W : 36; H = H > 0 ? H : 80;
  var k = 300 / H, w = W * k, x = 30, y = 20, b = y + H * k, cx = x + w - BORE_IN * k, cy = b - BORE_UP * k, r = BORE_R * k;
  var o = svgOpen(560, 380) +
    '<rect x="' + x + '" y="' + y + '" width="' + w + '" height="' + (H * k) + '" fill="#fff" stroke="#111" stroke-width="4"/>' +
    '<circle cx="' + cx + '" cy="' + cy + '" r="' + r + '" fill="#111"/>' +
    '<line x1="' + cx + '" y1="' + (cy + r + 2) + '" x2="' + cx + '" y2="' + b + '" stroke="#16a34a" stroke-width="4"/>' +
    '<path d="M' + cx + ' ' + (cy + r + 2) + ' l-6 11 h12z M' + cx + ' ' + b + ' l-6 -11 h12z" fill="#16a34a"/>' +
    '<rect x="' + (cx - 16) + '" y="' + (cy - 16) + '" width="32" height="32" fill="none" stroke="#2563eb" stroke-width="2.5" stroke-dasharray="5 4"/>' +
    '<text x="' + (x + w / 2) + '" y="' + (b + 26) + '" text-anchor="middle" font-size="15" fill="#64748b">Whole door, to scale</text>';
  var Z = 44, zx = 250, zy = 40, zw = 290, zh = 270, hx = zx + zw - BORE_IN * Z, hy = zy + 95, hr = BORE_R * Z, bot = zy + zh;
  o += '<line x1="' + (cx + 16) + '" y1="' + (cy - 16) + '" x2="' + zx + '" y2="' + zy + '" stroke="#2563eb" stroke-width="2" stroke-dasharray="5 4"/>' +
    '<line x1="' + (cx + 16) + '" y1="' + (cy + 16) + '" x2="' + zx + '" y2="' + bot + '" stroke="#2563eb" stroke-width="2" stroke-dasharray="5 4"/>' +
    '<rect x="' + zx + '" y="' + zy + '" width="' + zw + '" height="' + zh + '" fill="#fff" stroke="#2563eb" stroke-width="3" stroke-dasharray="8 5"/>' +
    '<line x1="' + (zx + zw) + '" y1="' + zy + '" x2="' + (zx + zw) + '" y2="' + bot + '" stroke="#111" stroke-width="5"/>' +
    '<circle cx="' + hx + '" cy="' + hy + '" r="' + hr + '" fill="#e2e8f0" stroke="#111" stroke-width="4"/>' +
    '<line x1="' + (hx - hr - 18) + '" y1="' + (hy + hr) + '" x2="' + (hx + hr + 18) + '" y2="' + (hy + hr) + '" stroke="#16a34a" stroke-width="3" stroke-dasharray="6 4"/>' +
    '<line x1="' + hx + '" y1="' + (hy + hr) + '" x2="' + hx + '" y2="' + (bot - 4) + '" stroke="#16a34a" stroke-width="5"/>' +
    '<path d="M' + hx + ' ' + (hy + hr) + ' l-9 15 h18z" fill="#16a34a"/>' +
    '<text x="' + (zx + 12) + '" y="' + (hy + hr + 26) + '" font-size="17" fill="#16a34a">bottom of the hole</text>' +
    '<text x="' + (hx - 14) + '" y="' + (bot - 40) + '" text-anchor="end" font-size="16" fill="#16a34a">down to the</text>' +
    '<text x="' + (hx - 14) + '" y="' + (bot - 20) + '" text-anchor="end" font-size="16" fill="#16a34a">bottom of the door</text>' +
    '<text x="' + (zx + zw / 2) + '" y="' + (zy - 12) + '" text-anchor="middle" font-size="16" fill="#2563eb">Zoomed in</text>';
  return o + '</svg>';
}
/* backset: a close up of the door edge to scale */
function backsetSvg(){
  var k = 50, R = 470, top = 30, cx = R - BORE_IN * k, cy = top + 4 * k, r = BORE_R * k;
  return svgOpen(520, 380) +
    '<path d="M' + (R - 6 * k) + ' ' + top + ' H' + R + ' V' + (top + 8 * k) + ' H' + (R - 6 * k) + '" fill="#fff" stroke="#111" stroke-width="4"/>' +
    '<path d="M' + (R - 6 * k) + ' ' + top + ' l-8 40 l16 40 l-16 40 l16 40 l-16 40 l16 40 l-16 40 l8 40" fill="none" stroke="#94a3b8" stroke-width="2"/>' +
    '<circle cx="' + cx + '" cy="' + cy + '" r="' + r + '" fill="#e2e8f0" stroke="#111" stroke-width="4"/>' +
    '<line x1="' + (cx + r) + '" y1="' + cy + '" x2="' + R + '" y2="' + cy + '" stroke="#2563eb" stroke-width="5"/>' +
    '<path d="M' + (cx + r) + ' ' + cy + ' l13 -8 v16z M' + R + ' ' + cy + ' l-13 -8 v16z" fill="#2563eb"/>' +
    '<text x="' + R + '" y="' + (top + 8 * k + 24) + '" text-anchor="end" font-size="16" fill="#64748b">door edge</text>' +
    '<text x="200" y="372" text-anchor="middle" font-size="15" fill="#64748b">Close up of the door edge, to scale</text></svg>';
}
/* looking down on the top of the doors: the T astragal (Andrew's picture) */
function astragalSvg(){
  return '<svg viewBox="0 0 600 320" width="560" height="300" font-family="Segoe UI,Arial" font-weight="700">' +
    '<text x="300" y="26" text-anchor="middle" font-size="18" fill="#334155">Looking down on the top of the doors</text>' +
    '<rect x="30" y="140" width="380" height="64" fill="#fff" stroke="#111" stroke-width="3"/>' +
    '<text x="215" y="178" text-anchor="middle" font-size="19" fill="#111">Passive door</text>' +
    '<rect x="432" y="140" width="150" height="64" fill="#f1f5f9" stroke="#94a3b8" stroke-width="2" stroke-dasharray="7 5"/>' +
    '<text x="507" y="178" text-anchor="middle" font-size="16" fill="#94a3b8">Active door</text>' +
    '<path d="M410 140 L410 204 L432 204 L432 140 L470 140 L470 122 L370 122 L370 140 Z" fill="#fde68a" stroke="#b45309" stroke-width="3" stroke-linejoin="round"/>' +
    '<text x="420" y="84" text-anchor="middle" font-size="16" fill="#b45309">T astragal (cap on the face,</text>' +
    '<text x="420" y="104" text-anchor="middle" font-size="16" fill="#b45309">stem fills the gap)</text>' +
    '<line x1="410" y1="210" x2="410" y2="262" stroke="#2563eb" stroke-width="3"/><line x1="432" y1="210" x2="432" y2="262" stroke="#2563eb" stroke-width="3"/>' +
    '<line x1="360" y1="250" x2="410" y2="250" stroke="#2563eb" stroke-width="3"/><line x1="432" y1="250" x2="482" y2="250" stroke="#2563eb" stroke-width="3"/>' +
    '<path d="M410 250 l-14 -8 v16z M432 250 l14 -8 v16z" fill="#2563eb"/>' +
    '<text x="300" y="300" text-anchor="middle" font-size="22" fill="#2563eb">Measure the width of the T astragal stem</text></svg>';
}
function hingeSvg(txt){
  /* Andrew 26 Dec: a SIDE view, looking straight at the hinge edge of the
     door. The engraving is only in the TOP hinge pocket. True scale: edge
     1 3/8", pocket 3 1/2" x 1 1/8", 7" from the top (19 px per inch on the
     left, 57 px per inch in the zoom). */
  var t = esc(txt || 'SMI 1');
  return svgOpen(460, 400) +
    '<text x="83" y="26" text-anchor="middle" font-size="15" fill="#334155">Top of door</text>' +
    '<rect x="70" y="40" width="26" height="304" fill="#f5e6c8" stroke="#111" stroke-width="2"/>' +
    '<line x1="70" y1="344" x2="96" y2="344" stroke="#f5e6c8" stroke-width="4"/>' +
    '<rect x="70" y="173" width="21" height="67" fill="#d9b77e" stroke="#b45309" stroke-width="3"/>' +
    '<text x="83" y="372" text-anchor="middle" font-size="15" fill="#334155">Hinge edge</text>' +
    '<line x1="91" y1="173" x2="270" y2="100" stroke="#b45309" stroke-width="2" stroke-dasharray="6 5"/>' +
    '<line x1="91" y1="240" x2="270" y2="300" stroke="#b45309" stroke-width="2" stroke-dasharray="6 5"/>' +
    '<text x="309" y="58" text-anchor="middle" font-size="17" font-weight="700" fill="#b45309">Top hinge pocket</text>' +
    '<rect x="270" y="72" width="78" height="256" fill="#f5e6c8" stroke="#111" stroke-width="2"/>' +
    '<rect x="270" y="100" width="64" height="200" fill="#d9b77e" stroke="#b45309" stroke-width="4"/>' +
    '<text x="302" y="200" text-anchor="middle" dominant-baseline="central" font-size="30" font-weight="800" fill="#78350f" transform="rotate(-90 302 200)">' + t + '</text>' +
    '<text x="230" y="394" text-anchor="middle" font-size="17" fill="#64748b">Look in the top hinge pocket</text></svg>';
}

/* ---------- the check card --------------------------------------------------- */
var EIGHTHS = ['0', '1/8', '1/4', '3/8', '1/2', '5/8', '3/4', '7/8'];
var STEMS = [['1/8', .125], ['1/4', .25], ['3/8', .375], ['1/2', .5], ['5/8', .625], ['3/4', .75], ['7/8', .875], ['1"', 1], ['1 1/8', 1.125]];

function door(d, ctx){
  addCss();
  var l = d.line, o = d.order, swing = inList(SWING, l.type_id);
  var wrap = document.createElement('div'); wrap.className = 'szc';
  wrap.innerHTML = '<div class="cd"><div class="hd"><div class="no">' + esc(d.label) + '</div><div><div class="t">' + esc(d.title || '') + '</div><div class="s">Getting the drawing&hellip;</div></div></div></div>';
  document.body.appendChild(wrap);
  ctx.rpc('finish_door_facts', { p_panel: d.panel.id }).catch(function(){ return {}; }).then(function(facts){
    facts = facts || {};
    var need = astragalWanted(d);
    return (need ? astragalFromPdf(ctx, d, facts) : Promise.resolve(null)).then(function(ast){ build(facts, need, ast); });
  });

  var items = [], cur = 0, entry = { inch: '', frac: null }, still = null, saving = false;
  function build(facts, needAst, ast){
    if (swing) {
      items.push({ key: 'hinge', kind: 'show', name: 'Hinge Engraving', show: engraving(o, l), want: true, got: [] });
      if (needAst) {
        var flat = ast != null && Math.abs(ast) < 0.001;
        items.push({ key: 'ast', kind: 'yn', name: 'Astragal Installed?', sub: flat ? 'Flat astragal' : 'T astragal', want: true, got: [] });
        if (!flat) {
          items.push({ key: 'bolt', kind: 'yn', name: 'Flush Bolt Machined Out?', sub: 'T astragal only', want: true, got: [] });
          items.push({ key: 'stem', kind: 'stem', name: 'Astragal Width', sub: 'the T stem', want: ast != null && ast > 0 ? ast : null, got: [] });
        }
      }
    } else {
      var sz = sizeFor(d, ctx.D), bore = boreFor(d, facts);
      d._W = sz.w; d._H = sz.h;
      items.push({ key: 'h', kind: 'num', name: 'Height', sub: 'top to bottom', want: sz.h > 0 ? sz.h : null, got: [] });
      items.push({ key: 'w', kind: 'num', name: 'Width', sub: 'edge to edge', want: sz.w > 0 ? sz.w : null, got: [] });
      items.push({ key: 'bore', kind: 'yn', name: 'Bore Hole', sub: 'is there one?', want: !!bore, got: [], noShow: true });
      items.push({ key: 'bh', kind: 'num', name: 'A: Bore Height', sub: 'to the bottom of the hole', want: BORE_UP - BORE_R, got: [], onlyBore: true });
      items.push({ key: 'bs', kind: 'num', name: 'B: Backset', sub: 'edge to the hole', want: BORE_IN - BORE_R, got: [], onlyBore: true });
    }
    cur = 0; draw();
  }
  function boreSaid(){ var b = items.filter(function(x){ return x.key === 'bore'; })[0]; return b && b.ok ? b.got[b.got.length - 1] : null; }
  function live(){ return items.filter(function(x){ return !x.onlyBore || boreSaid() === true; }); }
  function fmt(v){ return inch(ctx, v); }
  function chip(x, i){
    var L = live(), on = L[cur] === x, off = x.onlyBore && boreSaid() !== true;
    var cls = off ? 'off' : x.ok ? 'ok' : x.bad ? 'bad' : on ? 'on' : '';
    var sub = off ? 'only with a bore' : x.ok ? 'Good' : x.bad ? (x.got.length > 1 ? 'checked twice' : 'off, check again') : (x.sub || '');
    var val = '';
    if (x.kind === 'num' || x.kind === 'stem') val = x.got.length ? '<i>' + fmt(x.got[x.got.length - 1]) + '</i>' : '<i class="e">to measure</i>';
    else val = x.got.length ? '<i>' + (x.got[x.got.length - 1] ? 'Yes' : 'No') + '</i>' : '<i class="e">Yes or No</i>';
    return '<div class="chip ' + cls + '" data-chip="' + items.indexOf(x) + '"><b>' + esc(x.kind === 'show' ? x.name + ' ' + x.show : x.name) + '</b><span>' + esc(sub) + '</span>' + val +
      (x.ok ? '<em>&#10003;</em>' : x.bad ? '<em>&#10007;</em>' : '') + '</div>';
  }
  function head(tag, red){
    return '<div class="hd"><div class="no">' + esc(d.label) + '</div><div><div class="t">' + esc(d.title || '') + '</div><div class="s">' + esc(d.sub || '') + '</div></div>' +
      '<div class="tag' + (red ? ' red' : '') + '">' + esc(tag) + '</div></div>';
  }
  function keypad(){
    return '<div class="kp">' + '1234567890'.split('').map(function(n){ return '<button data-dig="' + n + '">' + n + '</button>'; }).join('') + '</div>' +
      '<div class="kp" style="grid-template-columns:1fr 1fr"><button class="x" data-clear>Clear</button><button class="x" data-back>Back</button></div>';
  }
  function fracs(){
    return '<div class="fr">' + EIGHTHS.map(function(f, i){ return '<button data-fr="' + i + '"' + (entry.frac === i ? ' class="sel"' : '') + '>' + f + (i ? '' : '<small>exact</small>') + '</button>'; }).join('') + '</div>';
  }
  function stems(){
    return '<div class="fr three">' + STEMS.map(function(s, i){ return '<button data-stem="' + i + '">' + s[0] + '</button>'; }).join('') + '</div>';
  }
  function drawingFor(x){
    if (x.key === 'h') return ['Measure the height, top to bottom', doorShape('h', d._W, d._H, x.bad ? '#dc2626' : null)];
    if (x.key === 'w') return ['Measure the width, edge to edge', doorShape('w', d._W, d._H, x.bad ? '#dc2626' : null)];
    if (x.key === 'bore') return ['Is there a 2 1/8" bore hole in this door?', doorShape('none', d._W, d._H)];
    if (x.key === 'bh') return ['A: bottom of the door to the bottom of the hole', boreHeightSvg(d._W, d._H)];
    if (x.key === 'bs') return ['B: edge of the door to the near edge of the hole', backsetSvg()];
    if (x.key === 'stem') return ['Measure the width of the T astragal stem', astragalSvg()];
    if (x.key === 'hinge') return ['Top hinge pocket engraving', hingeSvg(x.show)];
    return [x.name, astragalSvg()];
  }
  function leftFor(x){
    var h = '';
    if (x.bad && x.got.length === 1) h += '<div class="warn"><b>' + esc(x.name.replace(/\?$/, '')) + (x.kind === 'num' || x.kind === 'stem' ? ' does not match the drawing' : ': check again') + '</b>' +
      (x.kind === 'num' || x.kind === 'stem' ? 'Measure it again and enter what you get.' : 'Look again and answer what you see.') + '</div>';
    if (x.kind === 'num') {
      var v = entry.inch === '' ? '<span class="pl">type the inches</span>' : esc(entry.inch) + (entry.frac == null ? ' <span class="pl" style="font-size:28px">pick the eighths</span>' : (entry.frac ? ' ' + EIGHTHS[entry.frac] : '') + '"');
      h += '<div class="show"><small>' + esc(x.name) + '</small>' + v + '</div><div class="lab">Inches</div>' + keypad() + '<div class="lab">Eighths</div>' + fracs();
    } else if (x.kind === 'stem') {
      h += '<div class="show"><small>' + esc(x.name) + '</small><span class="pl">pick the size</span></div><div class="lab">T astragal stem width</div>' + stems();
    } else if (x.kind === 'show') {
      h += '<div class="say">This should be engraved in the top hinge pocket:</div><div class="eng">' + esc(x.show) + '</div>' +
        '<div class="say2">Same on the active and the passive door. Is it right?</div><div class="big"><button class="y" data-yn="1">Yes</button><button class="n" data-yn="0">No</button></div>';
    } else {
      h += '<div class="say">' + esc(x.name) + '</div>' + (x.key === 'bore' ? '<div class="say2">A 2 1/8" round hole for a finger pull.</div>' : '') +
        '<div class="big"><button class="y" data-yn="1">Yes</button><button class="n" data-yn="0">No</button></div>';
    }
    return h;
  }
  function allDone(){ return live().every(function(x){ return x.ok; }); }
  function draw(){
    if (still) return drawStill();
    var L = live(); if (cur >= L.length) cur = L.length - 1;
    var x = L[cur], done = allDone(), dr = drawingFor(x);
    var n = L.filter(function(y){ return y.ok; }).length;
    var tag = swing ? (items.length > 1 ? 'Astragal Check' : 'Hinge Check') : 'Size Check, ' + n + ' of ' + L.length + ' done';
    var bad1 = items.some(function(y){ return y.bad; });
    wrap.innerHTML = '<div class="cd">' + head(bad1 ? 'Check Again' : tag, bad1) + '<div class="chips">' + items.map(chip).join('') + '</div>' +
      '<div class="split"><div class="half">' + (done ? '<div class="say">Everything matches the drawing.</div><div class="say2">Save it and the door is initial sanded.</div>' : leftFor(x)) + '</div>' +
      '<div class="half"><div class="draw"><div class="dcap">' + esc(dr[0]) + '</div>' + dr[1] + '</div>' +
      '<div class="foot"><div class="note">' + (swing ? 'A No gets Check Again first.' : 'Type the inches, then tap the eighths. It moves to the next box by itself.') + '</div>' +
      '<button class="btn" data-cancel>Cancel</button><button class="btn go" data-save' + (done && !saving ? '' : ' disabled') + '>Save Door ' + esc(d.label) + '</button></div></div></div></div>';
  }
  function drawStill(){
    var x = still, last = x.got[x.got.length - 1], dr;
    var msg, big;
    if (x.kind === 'num' || x.kind === 'stem') {
      var diff = last - x.want;
      msg = esc(x.name) + ' is ' + fmt(Math.abs(diff)) + ' ' + (diff < 0 ? 'under' : 'over') + ' the drawing';
      big = 'Measured ' + x.got.map(fmt).join(', then ') + '. The drawing says ' + fmt(x.want) + '.';
      dr = x.key === 'stem' ? [esc(x.name) + ': drawing ' + fmt(x.want) + ', measured ' + fmt(last), astragalSvg()]
         : x.key === 'h' || x.key === 'w' ? [esc(x.name) + ': drawing ' + fmt(x.want) + ', measured ' + fmt(last), doorWithNumber(x.key, d._W, d._H, fmt(x.want))]
         : [esc(x.name) + ': drawing ' + fmt(x.want) + ', measured ' + fmt(last), x.key === 'bh' ? boreHeightSvg(d._W, d._H) : backsetSvg()];
    } else {
      msg = esc(x.kind === 'show' ? 'Hinge engraving is not ' + x.show : x.key === 'bore' ? (x.want ? 'There should be a bore hole' : 'There should be no bore hole') : x.name.replace('?', '') + ': No');
      big = 'Answered ' + x.got.map(function(g){ return g ? 'Yes' : 'No'; }).join(', then ') + ' after checking again.';
      dr = drawingFor(x);
    }
    wrap.innerHTML = '<div class="cd">' + head('Still Off', true) + '<div class="chips">' + items.map(chip).join('') + '</div>' +
      '<div class="split"><div class="half"><div class="warn"><b>' + msg + '</b>' + esc(big) + '</div>' +
      '<div class="say2" style="padding:6px 4px">This door goes on <b>Quality Hold</b>. It cannot be primed until the office takes it off hold. Brendan, Nathan and Andrew get an email with the order, the door and what was checked.</div></div>' +
      '<div class="half"><div class="draw"><div class="dcap">' + dr[0] + '</div>' + dr[1] + '</div>' +
      '<div class="foot"><div class="note"></div><button class="btn" data-cancel>Cancel</button><button class="btn red" data-hold' + (saving ? ' disabled' : '') + '>Quality Hold</button></div></div></div></div>';
  }
  function answer(x, val){
    x.got.push(val);
    var good = x.kind === 'num' || x.kind === 'stem' ? (x.want == null || Math.abs(val - x.want) <= TOL) : val === x.want;
    if (good) { x.ok = true; x.bad = false; entry = { inch: '', frac: null };
      var L = live(), nx = L.findIndex(function(y){ return !y.ok; }); cur = nx < 0 ? L.length - 1 : nx; return draw(); }
    entry = { inch: '', frac: null };
    if (x.got.length >= 2) { x.bad = true; still = x; return draw(); }
    x.bad = true; draw();
  }
  function record(){
    return { kind: swing ? 'swing' : 'door', items: items.filter(function(x){ return x.got.length || !x.onlyBore; }).map(function(x){
      return { key: x.key, name: x.kind === 'show' ? x.name + ' ' + x.show : x.name, kind: x.kind === 'num' || x.kind === 'stem' ? 'num' : 'yn',
               want: x.want, got: x.got, ok: !!x.ok, show: x.show || null };
    }) };
  }
  function problem(){
    var x = still; if (!x) return '';
    if (x.kind === 'num' || x.kind === 'stem') return x.name + ' measured ' + x.got.map(fmt).join(' then ') + ', drawing ' + fmt(x.want);
    if (x.kind === 'show') return 'Hinge engraving not ' + x.show + ' (checked twice)';
    if (x.key === 'bore') return x.want ? 'No bore hole, the drawing has one' : 'Bore hole found, the drawing has none';
    return x.name.replace('?', '') + ': No (checked twice)';
  }
  function close(){ wrap.remove(); document.removeEventListener('keydown', onKey, true); }
  function save(result){
    if (saving) return; saving = true; draw();
    ctx.rpc('finish_size_check', { p_panel: d.panel.id, p_answers: record(), p_result: result, p_problem: result === 'hold' ? problem() : null })
      .then(function(r){ close(); ctx.done(r); }, function(e){ saving = false; draw(); ctx.oops(e); });
  }
  function onKey(e){
    // a Bluetooth keyboard or a Disto in keyboard mode: digits, Backspace, Enter
    if (still) return;
    var x = live()[cur]; if (!x || x.kind !== 'num') return;
    if (/^[0-9]$/.test(e.key)) { e.preventDefault(); e.stopPropagation(); if (entry.inch.length < 3) entry.inch += e.key; draw(); }
    else if (e.key === 'Backspace') { e.preventDefault(); e.stopPropagation(); entry.inch = entry.inch.slice(0, -1); draw(); }
  }
  document.addEventListener('keydown', onKey, true);
  wrap.addEventListener('click', function(e){
    var t = e.target.closest('button,[data-chip]'); if (!t) return;
    if (t.hasAttribute('data-cancel')) { close(); return ctx.cancel(); }
    if (t.hasAttribute('data-save')) return save('pass');
    if (t.hasAttribute('data-hold')) return save('hold');
    if (still) return;
    var L = live(), x = L[cur];
    if (t.dataset.chip != null) { var it = items[Number(t.dataset.chip)], k = L.indexOf(it); if (k >= 0 && !it.bad) { cur = k; entry = { inch: '', frac: null }; draw(); } return; }
    if (t.dataset.dig != null) { if (entry.inch.length < 3) entry.inch += t.dataset.dig; entry.inch = entry.inch.replace(/^0+(?=\d)/, ''); return draw(); }
    if (t.hasAttribute('data-clear')) { entry = { inch: '', frac: null }; return draw(); }
    if (t.hasAttribute('data-back')) { entry.inch = entry.inch.slice(0, -1); entry.frac = null; return draw(); }
    if (t.dataset.fr != null) {
      if (entry.inch === '') { entry.frac = null; return draw(); }
      return answer(x, Number(entry.inch) + Number(t.dataset.fr) / 8);
    }
    if (t.dataset.stem != null) return answer(x, STEMS[Number(t.dataset.stem)][1]);
    if (t.dataset.yn != null) return answer(x, t.dataset.yn === '1');
  });
}

/* ---------- trim: the size shows, Yes or No (Andrew 26 Dec) ---------------- */
function trim(t, ctx){
  addCss();
  var wrap = document.createElement('div'), nos = 0, saving = false; wrap.className = 'szc';
  document.body.appendChild(wrap);
  function draw(){
    var again = nos === 1, gone = nos >= 2;
    wrap.innerHTML = '<div class="cd"><div class="hd"><div class="no">' + esc(t.code) + '</div><div><div class="t">' + esc(t.title || '') + '</div><div class="s">' + esc(t.sub || '') + '</div></div>' +
      '<div class="tag' + (nos ? ' red' : '') + '">' + (gone ? 'Remake' : again ? 'Measure Again' : 'Trim Check') + '</div></div>' +
      '<div class="split"><div class="half">' +
      (gone ? '<div class="warn"><b>' + esc(t.name) + ' is not ' + esc(inch(ctx, t.len)) + '</b>Answered No twice.</div>' +
              '<div class="say2" style="padding:6px 4px">It goes back to Cutting as a remake: it shows as not cut on the Cutting screen again. Nathan, Brendan and Andrew get an email.</div>'
            : (again ? '<div class="warn"><b>Measure it again</b>Check the length once more.</div>' : '') +
              '<div class="say">' + esc(t.name) + ' should be</div><div class="eng" style="font-size:80px">' + esc(inch(ctx, t.len)) + '</div>' +
              '<div class="say2">Is it this length?</div><div class="big"><button class="y" data-yn="1">Yes</button><button class="n" data-yn="0">No</button></div>') +
      '</div><div class="half"><div class="draw"><div class="dcap">' + esc(t.name) + ': end to end</div>' +
      svgOpen(460, 200) + '<rect x="20" y="70" width="420" height="40" fill="#fff" stroke="#111" stroke-width="4"/>' +
      '<line x1="20" y1="140" x2="440" y2="140" stroke="#2563eb" stroke-width="5"/><path d="M20 140 l14 -9 v18z M440 140 l-14 -9 v18z" fill="#2563eb"/></svg></div>' +
      '<div class="foot"><div class="note"></div><button class="btn" data-cancel>Cancel</button>' +
      (gone ? '<button class="btn red" data-remake' + (saving ? ' disabled' : '') + '>Send Back To Cutting</button>' : '') + '</div></div></div></div>';
  }
  function close(){ wrap.remove(); }
  function save(result){
    if (saving) return; saving = true; draw();
    ctx.rpc('finish_trim_check', { p_line: t.line.id, p_part: t.part, p_answers: { kind: 'trim', items: [{ key: t.part, name: t.name + ' ' + inch(ctx, t.len), kind: 'yn', want: true, got: result === 'pass' ? (nos ? [false, true] : [true]) : [false, false], ok: result === 'pass' }] },
                                    p_result: result, p_code: t.scanned || null })
      .then(function(r){ close(); ctx.done(r); }, function(e){ saving = false; draw(); ctx.oops(e); });
  }
  wrap.addEventListener('click', function(e){
    var b = e.target.closest('button'); if (!b) return;
    if (b.hasAttribute('data-cancel')) { close(); return ctx.cancel(); }
    if (b.hasAttribute('data-remake')) return save('remake');
    if (b.dataset.yn === '1') return save('pass');
    if (b.dataset.yn === '0') { nos++; draw(); }
  });
  draw();
}

window.GidcSizeCheck = { door: door, trim: trim, engraving: engraving, sizeFor: sizeFor, boreFor: boreFor };
})();
