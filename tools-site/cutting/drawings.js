/* GIDC cutting screen: our own shop drawings for bifold, bypass and pivot
   doors (swing doors use the Prodim PDF). One letter page per opening, drawn
   as SVG, every panel to scale, finished panel width and height on every
   panel. Rules from Andrew, 18 Dec 2026:
   - Bifold: no holes. Single = A B, double = A B C D, all on one page.
     Taking off up to 3/4 inch per pair (1 1/2 on a double; Andrew 23 Dec, was 1 and 2): the same amount
     off ONE edge of every panel, left of A, right of B, left of C, right of D
     (Andrew 21 Dec: doubles follow the single rule, every panel trimmed).
     More than that: equally off both edges of every panel.
   - Bypass: a handle hole only when the handle is Finger Pull Round or
     Square. 2 1/8 bore, centre 36 up from the bottom, 2 3/8 in from the edge.
     A left edge, B right, C left, D right. A 3 door system: no hole on the
     middle door, unless middle door finger pulls were ticked (Quotation
     Utility / Final Measure): then holes on both its edges.
   - Pivot: finished width and height, no holes. */
(function (root) {
  'use strict';

  // 29.375 -> 29 3/8"
  function frac(v, unit, den) {
    unit = unit === undefined ? '"' : unit;
    var neg = v < 0; v = Math.abs(v);
    // 32nds (21 Dec: 1/32" bifold trims printed as 1/16"); Andrew 23 Dec: bifolds only to the
    // nearest 1/16 (thin edges, the shop does not measure 1/32), see frac16 and bifoldCuts
    var D = den || 32, s = Math.round(v * D + 1e-9), whole = Math.floor(s / D), n = s % D, d = D;
    while (n && n % 2 === 0) { n /= 2; d /= 2; }
    var out = (whole ? String(whole) : '') + (n ? (whole ? ' ' : '') + n + '/' + d : '');
    return (neg ? '-' : '') + (out || '0') + unit;
  }

  // How much comes off each edge of each bifold panel.
  // blankW = width of the stock blank(s) together, finishedW = the finished bifold.
  // nearest 1/16 (never 0 when something comes off). The factory set is already 1/2" under its
  // nominal size, so rounding an edge by up to 1/32 never makes a set wider than its opening.
  function frac16(v, unit) { return frac(v, unit, 16); }
  var FR = frac;   // the helpers below print with FR: frac16 while a bifold is drawn
  function up16(v) { return v > 1e-9 ? Math.max(1, Math.round(v * 16 + 1e-9)) / 16 : 0; }
  function bifoldCuts(panels, blankW, finishedW) {
    var off = Math.max(0, blankW - finishedW);
    var limit = panels === 4 ? 1.5 : 0.75;   // Andrew 23 Dec: 3/8" is the safe most off one side of a panel (was 1" single, 2" double)
    var cuts = [];
    for (var i = 0; i < panels; i++) cuts.push({ left: 0, right: 0 });
    if (off <= limit + 1e-9) {
      // Andrew 21 Dec: left of A, right of B, left of C, right of D, all the same
      cuts.forEach(function (c, i) { if (i % 2 === 0) c.left = off / panels; else c.right = off / panels; });
    } else {
      var e = off / (panels * 2);
      cuts.forEach(function (c) { c.left = e; c.right = e; });
    }
    // one side or both is decided on the exact amount above; what comes off each edge is then rounded
    // to 1/16 and the finished sizes come from the rounded amounts, so the shown numbers add up exactly
    cuts.forEach(function (c) { c.left = up16(c.left); c.right = up16(c.right); });
    var shown = cuts.reduce(function (a, c) { return a + c.left + c.right; }, 0);
    // Andrew 23 Dec: warn (only) when an edge loses more than 3/8" even with both sides cut
    return { off: off, shown: shown, limit: limit, cuts: cuts, outsideOnly: off <= limit + 1e-9, heavy: off / (panels * 2) > 0.375 + 1e-9 };
  }

  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); }

  // Sheet: 850 x 1100 (letter at 100 per inch)
  function sheet(o, body) {
    // Andrew 21 Dec: drawings bigger on screen. The order and door details are a
    // compact header (the side panel shows them too), so the doors get the room.
    var shift = o.bigNote ? 115 : 150, h = '';
    var SH = o.sheetBottom ? Math.min(905, Math.max(600, o.sheetBottom - shift)) : 905;
    h += '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 850 ' + SH + '" width="850" height="' + SH + '" font-family="Segoe UI, Arial, sans-serif">';
    h += '<rect width="850" height="' + SH + '" fill="#fff"/>';
    var line1 = String(o.project || '') + '   ·   ' + String(o.doorName || '');
    var jobTxt = 'Job ' + String(o.job || '') + ' · Cut ' + String(o.cutDate || ''), jobW = Math.min(jobTxt.length * 18 * 0.55, 300);
    h += '<text x="30" y="34" font-size="26" font-weight="800"' + fitW(line1, 26, 790 - jobW - 24) + '>' + esc(line1) + '</text>';
    h += '<text x="820" y="34" font-size="18" font-weight="700" text-anchor="end"' + fitW(jobTxt, 18, 300) + '>' + esc(jobTxt) + '</text>';
    var line2 = [o.location, o.blank ? 'Blank ' + o.blank : ''].filter(Boolean).join('   ·   ');
    h += '<text x="30" y="62" font-size="19"' + (line2.length * 19 * 0.52 > 790 ? ' textLength="790" lengthAdjust="spacingAndGlyphs"' : '') + '>' + esc(line2) + '</text>';
    // the CNC loading banner Andrew asked for on every drawing
    h += '<rect x="30" y="74" width="790" height="44" rx="6" fill="#111"/>';
    h += '<text x="425" y="104" font-size="22" font-weight="700" fill="#ffd400" text-anchor="middle"' + (String(o.banner || '').length * 12.5 > 770 ? ' textLength="770" lengthAdjust="spacingAndGlyphs"' : '') + '>' + esc(o.banner) + '</text>';
    if (o.bigNote) {
      h += '<rect x="30" y="124" width="790" height="40" rx="6" fill="#c00000"/>';
      h += '<text x="425" y="152" font-size="22" font-weight="700" fill="#fff" text-anchor="middle">' + esc(o.bigNote) + '</text>';
    }
    h += '<g transform="translate(0,-' + shift + ')">' + body + '</g>';
    h += '</svg>';
    return h;
  }

  var DIM_SCALE = 2.0;
  // squeeze a long line of text into the 770 wide sheet
  function fitLen(txt, fs) { return String(txt).length * fs * 0.55 > 770 ? ' textLength="770" lengthAdjust="spacingAndGlyphs"' : ''; }
  // dimension line with arrows; horizontal if y1==y2
  function dim(x1, y1, x2, y2, label, opts) {
    opts = opts || {};
    var col = opts.color || '#d00000', h = '';
    var horiz = Math.abs(y1 - y2) < 0.01;
    h += '<line x1="' + x1 + '" y1="' + y1 + '" x2="' + x2 + '" y2="' + y2 + '" stroke="' + col + '" stroke-width="1.3" marker-start="url(#a)" marker-end="url(#a)"/>';
    // Andrew 21 Dec: dimensions bigger so they read on screen; shrunk only when the line is too short for them
    var fs = Math.round((opts.size || 15) * (opts.noScale ? 1 : DIM_SCALE));
    var room = (horiz ? Math.abs(x2 - x1) : Math.abs(y2 - y1)) + 16, want = String(label).length * fs * 0.56;
    if (want > room) fs = Math.max(14, Math.floor(room / (String(label).length * 0.56)));
    if (horiz) h += '<text x="' + ((x1 + x2) / 2) + '" y="' + (y1 - 6) + '" font-size="' + fs + '" fill="' + col + '" text-anchor="middle" font-weight="' + (opts.bold ? 700 : 400) + '">' + esc(label) + '</text>';
    else h += '<text transform="translate(' + (x1 - 8) + ',' + ((y1 + y2) / 2) + ') rotate(-90)" font-size="' + fs + '" fill="' + col + '" text-anchor="middle" font-weight="' + (opts.bold ? 700 : 400) + '">' + esc(label) + '</text>';
    return h;
  }
  var DEFS = '<defs><marker id="a" viewBox="0 0 10 10" refX="5" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0,1 L9,5 L0,9 z" fill="#d00000"/></marker><marker id="b" viewBox="0 0 10 10" refX="5" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0,1 L9,5 L0,9 z" fill="#0050c8"/></marker>' +
             '<pattern id="hatch" width="6" height="6" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><rect width="6" height="6" fill="#ffe0e0"/><line x1="0" y1="0" x2="0" y2="6" stroke="#d00000" stroke-width="2"/></pattern></defs>';

  // Lay panels out to scale inside the drawing box (x 70..800, y 330..980)
  // squeeze a label into maxW pixels when it would run longer
  function fitW(txt, fs, maxW) { return String(txt).length * fs * 0.53 > maxW ? ' textLength="' + Math.max(maxW, 10) + '" lengthAdjust="spacingAndGlyphs"' : ''; }

  function layout(widths, height, gapIn, area) {
    area = area || { w: 720, h: 560, y: 330 };
    var total = widths.reduce(function (a, b) { return a + b; }, 0) + gapIn * (widths.length - 1);
    var k = Math.min(area.w / total, area.h / height);
    var x = (area.cx || 425) - total * k / 2, y = area.y;
    var boxes = widths.map(function (w) { var b = { x: x, y: y, w: w * k, h: height * k }; x += (w + gapIn) * k; return b; });
    return { k: k, boxes: boxes };
  }

  /* Andrew 22 Dec (his sketch): across the top of a cut panel, what comes off each
     edge and the finished width between them; when both edges are cut, under the
     panel the FIRST CUT, from the first cut line to the edge that is still uncut.
     One edge cut: no first cut, the finished width on top is the cut. */
  function offTop(bx, c, fx, fw) {
    if (!(c.left > 0 || c.right > 0)) return '';
    // left amount on a higher row than the right one, so neighbouring panels never run into each other
    var h = '', yl = bx.y - 76, yr = bx.y - 56;
    var tick = function (x, y) { return '<line x1="' + x + '" y1="' + (y + 4) + '" x2="' + x + '" y2="' + (bx.y - 2) + '" stroke="#d00000" stroke-width="1"/>'; };
    if (c.left > 0) h += tick(bx.x, yl) + tick(fx, yl) + '<text x="' + (fx + 1) + '" y="' + yl + '" font-size="19" font-weight="800" fill="#d00000" text-anchor="end">' + esc(FR(c.left)) + ' &#8594;</text>';
    if (c.right > 0) h += tick(fx + fw, yr) + tick(bx.x + bx.w, yr) + '<text x="' + (fx + fw - 1) + '" y="' + yr + '" font-size="19" font-weight="800" fill="#d00000">&#8592; ' + esc(FR(c.right)) + '</text>';
    return h;
  }
  function firstCut(bx, c, fx, startW) {
    if (!(c.left > 0 && c.right > 0)) return '';
    var y = bx.y + bx.h + 16, x2 = bx.x + bx.w, mid = (fx + x2) / 2, t = FR(startW - c.left);
    return '<line x1="' + fx + '" y1="' + (bx.y + bx.h) + '" x2="' + fx + '" y2="' + (y + 8) + '" stroke="#0050c8"/><line x1="' + x2 + '" y1="' + (bx.y + bx.h) + '" x2="' + x2 + '" y2="' + (y + 8) + '" stroke="#0050c8"/>' +
      '<line x1="' + fx + '" y1="' + y + '" x2="' + x2 + '" y2="' + y + '" stroke="#0050c8" stroke-width="1.5" marker-start="url(#b)" marker-end="url(#b)"/>' +
      '<text x="' + mid + '" y="' + (y + 25) + '" font-size="22" font-weight="800" fill="#0050c8" text-anchor="middle"' + fitW(t, 22, bx.w + 4) + '>' + esc(t) + '</text>' +
      '<text x="' + mid + '" y="' + (y + 46) + '" font-size="18" font-weight="800" fill="#0050c8" text-anchor="middle"' + fitW('FIRST CUT', 18, bx.w + 4) + '>FIRST CUT</text>';
  }

  // Andrew 22 Dec: the finished width drives the cut, so the panel must really be the width the math starts from
  function checkNote(y, startW) {
    var t = 'Panel Should Measure ' + FR(startW) + '. Mark Out Reductions First And Confirm Final Cut Width Before Cutting.';
    return '<rect x="40" y="' + y + '" width="770" height="40" rx="6" fill="#fff4d6" stroke="#b45309"/>' +
      '<text x="425" y="' + (y + 26) + '" font-size="18" font-weight="800" fill="#7c2d12" text-anchor="middle"' + fitW(t, 18, 750) + '>' + esc(t) + '</text>';
  }

  function heavyNote(y, e) {
    var t = 'WARNING: ' + FR(e) + ' off each edge, more than the safe 3/8". Check the panel before cutting.';
    return '<rect x="40" y="' + y + '" width="770" height="30" rx="6" fill="#dc2626"/><text x="425" y="' + (y + 21) + '" font-size="17" font-weight="800" fill="#fff" text-anchor="middle"' + fitW(t, 18, 750) + '>' + esc(t) + '</text>';
  }

  function bifold(o) {
    FR = frac16;
    try { return bifoldDraw(o); } finally { FR = frac; }
  }
  function bifoldDraw(o) {
    // o: panels 2|4, nominalW (factory size, all units together: 30, or 72 for
    // two 36s), factoryW (their real width out of the box: the factory has
    // already taken the tolerance off so a 30 fits a 30 opening, Andrew 18 Dec),
    // openingW, height (finished). Off = nominal minus the opening.
    var n = o.panels, letters = 'ABCD'.slice(0, n).split('');
    var r = bifoldCuts(n, o.nominalW, o.openingW);
    var facP = o.factoryW / n;
    var fin = r.cuts.map(function (c) { return facP - c.left - c.right; });
    var finalW = o.factoryW - r.shown;
    var T = trimOf(o);
    var L = layout(fin.map(function () { return facP; }), o.height, n === 4 ? 2.5 : 3, T ? { w: 720, h: 293, y: 517 } : { w: 720, h: 433, y: 375 });
    var b = DEFS;
    if (T) b += trimViews(o, T, L);
    L.boxes.forEach(function (bx, i) {
      var c = r.cuts[i], k = L.k;
      b += '<rect x="' + bx.x + '" y="' + bx.y + '" width="' + bx.w + '" height="' + bx.h + '" fill="none" stroke="#999" stroke-dasharray="5 4"/>';
      if (c.left > 0) b += '<rect x="' + bx.x + '" y="' + bx.y + '" width="' + Math.max(c.left * k, 6) + '" height="' + bx.h + '" fill="url(#hatch)" stroke="#d00000"/>';
      if (c.right > 0) b += '<rect x="' + (bx.x + bx.w - Math.max(c.right * k, 6)) + '" y="' + bx.y + '" width="' + Math.max(c.right * k, 6) + '" height="' + bx.h + '" fill="url(#hatch)" stroke="#d00000"/>';
      var fx = bx.x + Math.max(c.left * k, c.left ? 6 : 0), fw = bx.w - Math.max(c.left * k, c.left ? 6 : 0) - Math.max(c.right * k, c.right ? 6 : 0);
      b += '<rect x="' + fx + '" y="' + bx.y + '" width="' + fw + '" height="' + bx.h + '" fill="#f4f7fb" stroke="#000" stroke-width="2"/>';
      b += '<text x="' + (fx + fw / 2) + '" y="' + (bx.y + bx.h / 2) + '" font-size="64" font-weight="800" fill="#c9d3e0" text-anchor="middle" dominant-baseline="middle">' + letters[i] + '</text>';
      if (o.pins && o.pins.indexOf(letters[i]) >= 0) b += '<text x="' + (fx + fw / 2) + '" y="' + (bx.y + 26) + '" font-size="18" font-weight="700" text-anchor="middle" fill="#333">PIN</text>';
      if (!(c.left > 0 || c.right > 0)) b += '<text x="' + (bx.x + bx.w / 2) + '" y="' + (bx.y - 56) + '" font-size="18" fill="#555" text-anchor="middle"' + fitW('factory ' + FR(facP), 18, bx.w + 4) + '>factory ' + FR(facP) + '</text>';
      b += offTop(bx, c, fx, fw);
      b += dim(fx, bx.y - 18, fx + fw, bx.y - 18, FR(fin[i]), { bold: true, size: 16 });
      b += firstCut(bx, c, fx, facP);
    });
    var first = L.boxes[0], last = L.boxes[L.boxes.length - 1];
    b += dim(first.x - 26, first.y, first.x - 26, first.y + first.h, FR(o.height) + ' finished height', { bold: true, size: 16 });
    // the final bifold width, big, under the panels (nothing else sits there)
    var y = first.y + first.h + (r.off > 0 && !r.outsideOnly ? 80 : 30);
    b += '<rect x="40" y="' + y + '" width="770" height="44" rx="6" fill="#e8f1ff" stroke="#0050c8"/>';
    b += '<text x="425" y="' + (y + 29) + '" font-size="21" font-weight="800" fill="#0050c8" text-anchor="middle">FINAL BIFOLD WIDTH ' + FR(finalW) + '   (' + n + ' panels at ' + FR(fin[0]) + ')</text>';
    var how = r.off <= 0 ? 'Opening ' + FR(o.openingW) + ' fits the factory ' + FR(o.nominalW) + ' bifold. Nothing comes off the width.' :
      r.outsideOnly ? 'Opening ' + FR(o.openingW) + ', factory ' + FR(o.nominalW) + ': ' + FR(r.off) + ' off (' + FR(r.limit) + ' or less), ' + FR(r.cuts[0].left || r.cuts[0].right) + ' off ' + (n === 4 ? 'the left of A, right of B, left of C and right of D.' : 'the left of A and the right of B.') :
      'Opening ' + FR(o.openingW) + ', factory ' + FR(o.nominalW) + ': ' + FR(r.off) + ' off (more than ' + FR(r.limit) + '), ' + FR(r.cuts[0].left) + ' off both edges of every panel.';
    // a trim over 3/8" an edge takes the place of the how line (Andrew 23 Dec: warn only)
    b += r.heavy ? heavyNote(y + 50, r.cuts[0].left) : '<text x="40" y="' + (y + 74) + '" font-size="21" font-weight="700"' + fitLen(how, 21) + '>' + esc(how) + '</text>';
    if (o.factoryH) b += '<text x="40" y="' + (y + 100) + '" font-size="21" font-weight="700">' + esc(o.offH > 0
      ? 'Height: factory ' + FR(o.factoryH) + ', ' + FR(o.offH) + ' off, finished ' + FR(o.height) + '.'
      : 'Height: factory ' + FR(o.factoryH) + ', nothing off.') + '</text>';
    if (r.off > 0) b += checkNote(y + (o.factoryH ? 114 : 88), facP);
    return sheet(o, b);
  }

  function bypass(o) {
    // o: doors 2|3|4, panelW, height, finger: 'Round'|'Square'|null
    var n = o.doors, letters = o.letters || 'ABCDEFGH'.slice(0, n).split('');
    var T = trimOf(o);
    var L = layout(letters.map(function () { return o.panelW; }), o.height, 3, T ? { w: 600, h: (T.strip > 0 ? 370 : (T.bumpL > 0 || T.bumpR > 0 ? 440 : 470)), y: 532 } : { w: 740, h: 630, y: 330, cx: 445 });
    var b = DEFS, k = L.k;
    if (T) b += trimViews(o, T, L);
    L.boxes.forEach(function (bx, i) {
      b += '<rect x="' + bx.x + '" y="' + bx.y + '" width="' + bx.w + '" height="' + bx.h + '" fill="#f4f7fb" stroke="#000" stroke-width="2"/>';
      b += '<text x="' + (bx.x + bx.w / 2) + '" y="' + (bx.y + bx.h / 2 - 60) + '" font-size="64" font-weight="800" fill="#c9d3e0" text-anchor="middle">' + letters[i] + '</text>';
      b += dim(bx.x, bx.y - 18, bx.x + bx.w, bx.y - 18, FR(o.panelW), { bold: true, size: 16 });
      var middle = n === 3 && i === 1;
      // one finger pull hole: 2 1/8 bore, centre 36 up, 2 3/8 in from the edge
      var hole = function (leftEdge, kind, vxAt, dimV) {
        var cx = leftEdge ? bx.x + 2.375 * k : bx.x + bx.w - 2.375 * k;
        var cy = bx.y + bx.h - 36 * k, rr = Math.max(2.125 / 2 * k, 5);
        if (kind === 'Square') b += '<rect x="' + (cx - rr) + '" y="' + (cy - rr) + '" width="' + 2 * rr + '" height="' + 2 * rr + '" fill="#fff" stroke="#0050c8" stroke-width="2.5"/>';
        else b += '<circle cx="' + cx + '" cy="' + cy + '" r="' + rr + '" fill="#fff" stroke="#0050c8" stroke-width="2.5"/>';
        var ex = leftEdge ? bx.x : bx.x + bx.w;
        var ly = cy - rr - 10 - (middle && !leftEdge ? 26 : 0);
        b += '<line x1="' + ex + '" y1="' + ly + '" x2="' + cx + '" y2="' + ly + '" stroke="#0050c8" stroke-width="1.5"/>';
        b += '<text x="' + (leftEdge ? ex + 4 : ex - 4) + '" y="' + (ly - 6) + '" font-size="20" font-weight="700" fill="#0050c8" text-anchor="' + (leftEdge ? 'start' : 'end') + '"' + fitW('2 3/8" to centre', 20, bx.w - 8) + '>2 3/8" to centre</text>';
        var vx = bx.x + bx.w * vxAt;
        b += '<line x1="' + cx + '" y1="' + cy + '" x2="' + vx + '" y2="' + cy + '" stroke="#0050c8" stroke-dasharray="3 3"/>';
        if (dimV) {
          b += '<line x1="' + vx + '" y1="' + cy + '" x2="' + vx + '" y2="' + (bx.y + bx.h) + '" stroke="#0050c8" stroke-width="1.2"/>';
          b += '<text transform="translate(' + (vx - 6) + ',' + (cy + (bx.y + bx.h - cy) / 2) + ') rotate(-90)" font-size="20" font-weight="700" fill="#0050c8" text-anchor="middle">36" to centre</text>';
        }
      };
      var under = function (txt, col) {
        // inside the top of the door, so it never meets the bump stop labels
        var parts = txt.split(', ');
        parts.forEach(function (t2, j) { b += '<text x="' + (bx.x + bx.w / 2) + '" y="' + (bx.y + 34 + j * 26) + '" font-size="21" fill="' + col + '" font-weight="700" text-anchor="middle"' + fitW(t2, 21, bx.w - 10) + '>' + esc(t2) + '</text>'; });
      };
      if (middle && o.midPulls) {
        // Andrew 18 Dec: ticked on the Quotation Utility / Final Measure: the
        // middle door gets a finger pull on its left AND right edge
        hole(true, o.finger || 'Round', 0.5, true); hole(false, o.finger || 'Round', 0.5, false);
        under('2 1/8" bore, LEFT and RIGHT edge', '#0050c8');
      } else if (o.finger && !middle) {
        // Andrew 18 Dec: A left, B right, C left, D right. 3 doors: A left, C right.
        var leftEdge = n === 3 ? i === 0 : i % 2 === 0;
        hole(leftEdge, o.finger, leftEdge ? 0.62 : 0.38, true);
        under('2 1/8" bore, ' + (leftEdge ? 'LEFT' : 'RIGHT') + ' edge', '#0050c8');
      } else if (o.finger && middle) {
        under('Middle door, no hole', '#555');
      }
    });
    var first = L.boxes[0];
    b += dim(first.x - 26, first.y, first.x - 26, first.y + first.h, FR(o.height) + ' finished height', { bold: true, size: 16 });
    var fnote = (o.finger ? 'Finger Pull ' + o.finger + ': 2 1/8" bore, centre 36" from the bottom, 2 3/8" in from the edge.' : (o.midPulls ? 'Middle door only: 2 1/8" bore, centre 36" from the bottom, 2 3/8" in from each edge.' : 'Handle: None. No holes.')) + (o.midPulls ? '  MIDDLE DOOR FINGER PULLS BOTH SIDES.' : '');
    // a wide set (3 or 4 wide doors) is limited by the width: end the sheet under the
    // doors, so the screen shows it bigger instead of leaving white space below
    var fy = T ? 1040 : Math.min(1010, first.y + first.h + 64);
    if (!T) o.sheetBottom = fy + 22;
    b += '<text x="40" y="' + fy + '" font-size="21" font-weight="700"' + fitLen(fnote, 21) + '>' + esc(fnote) + '</text>';
    return sheet(o, b);
  }

  /* Andrew 20 Dec: the valance, bump stops and floor strip go on the bypass
     drawing. Valance = MDF face with a 3/4 x 3 1/2 pine behind it (Andrew 20 Dec: the pine is 3 1/2), the pine 1/4
     shorter than the valance (1/8 each end) so it fits at install. Plan and
     side view above the doors, bump stops (3/4 x 3 1/2 pine) either side of the
     doors, the floor strip under them. Valance height: small valance for an
     opening 83" high or less, large over 83" (supplies rule). */
  var PINE_T = 0.75, PINE_W = 3.5, PINE_SHORT = 0.25;
  function trimOf(o) {
    var t = o.trim; if (!t) return null;
    var has = t.valance > 0 || t.bumpL > 0 || t.bumpR > 0 || t.strip > 0;
    return has ? t : null;
  }
  function trimViews(o, t, L) {
    var b = '', first = L.boxes[0], last = L.boxes[L.boxes.length - 1], k = L.k;
    var lbl = function (x, y, txt, size, anchor, col) { return '<text x="' + x + '" y="' + y + '" font-size="' + (size || 18) + '" font-weight="700" fill="' + (col || '#111') + '" text-anchor="' + (anchor || 'start') + '">' + esc(txt) + '</text>'; };
    if (t.valance > 0) {
      var vh = t.valanceH || 0, vt = t.valanceT || 0.5, pl = t.valance - PINE_SHORT;
      // PLAN VIEW, from above: the valance face in front, the pine behind it
      var top = 310, x0 = 70, w = 520, kk = w / t.valance, depth = 46;   // depth drawn bigger than scale so it reads
      b += lbl(x0, top - 22, (t.title || 'VALANCE') + '  PLAN VIEW (from above)', 18).replace('y="' + (top - 22) + '"', 'y="' + (top - 16) + '"');
      var pin = PINE_SHORT / 2 * kk;
      b += '<rect x="' + (x0 + Math.max(pin, 4)) + '" y="' + (top + 10) + '" width="' + (w - 2 * Math.max(pin, 4)) + '" height="' + depth + '" fill="#f3e3c3" stroke="#8a6a2f" stroke-width="1.5"/>';
      b += '<rect x="' + x0 + '" y="' + (top + 10 + depth) + '" width="' + w + '" height="12" fill="#fff" stroke="#000" stroke-width="2"/>';
      b += lbl(x0 + w / 2, top + 10 + depth / 2 + 5, 'PINE 3/4" x 3 1/2" · ' + FR(pl) + ' (1/4" shorter)', 17, 'middle', '#6b4f1d');
      b += dim(x0, top + 10 + depth + 46, x0 + w, top + 10 + depth + 46, (t.title || 'VALANCE') + ' ' + FR(t.valance), { bold: true, size: 15 });
      if (t.buildDown) b += lbl(x0 + w / 2, top + 10 + depth + 70, 'UNDER THE PINE: two 2x4s (1 1/2" x 3 1/2") stacked, ' + FR(pl) + ' each', 17, 'middle', '#6b4f1d');
      b += '<text x="' + (x0 + w) + '" y="' + (top + 4) + '" font-size="18" fill="#6b4f1d" text-anchor="end">1/8" short each end</text>';
      b += dim(x0 + w + 44, top + 10, x0 + w + 44, top + 10 + depth, '3 1/2"', { size: 18, bold: true, noScale: true });
      // SIDE VIEW (end on): an L, pine flat on top behind the face
      var stopFace = t.face === 'stop';
      var sx = 704, sy = 314, s2 = stopFace ? 24 : 16;   // px per inch; the mini valance is small, so drawn bigger
      b += lbl(sx - 30, top - 16, 'SIDE VIEW', 18);
      var fx2 = sx + vt * s2, fb = sy + vh * s2, ch = Math.min(vt * s2 * 0.6, 5);
      if (stopFace) {
        // Andrew 20 Dec: bifold top mini valance = a door stop (11 mm x 1 1/4") as the face,
        // installed with the narrow (moulded) part DOWN, flat back against the pine
        var T = vt * s2, Hh = vh * s2;
        b += '<path d="M' + sx + ',' + sy + ' L' + fx2 + ',' + sy + ' L' + fx2 + ',' + fb + ' L' + (sx + 0.45 * T) + ',' + fb +
             ' L' + (sx + 0.45 * T) + ',' + (fb - 0.12 * Hh) + ' Q' + (sx + 0.05 * T) + ',' + (fb - 0.2 * Hh) + ' ' + sx + ',' + (fb - 0.42 * Hh) + ' Z" fill="#fff" stroke="#000" stroke-width="2" stroke-linejoin="round"/>';
      } else {
        // the face board, with the small chamfer on its bottom front edge (Andrew's photo)
        b += '<path d="M' + sx + ',' + sy + ' L' + fx2 + ',' + sy + ' L' + fx2 + ',' + fb + ' L' + (sx + ch) + ',' + fb + ' L' + sx + ',' + (fb - ch) + ' Z" fill="#fff" stroke="#000" stroke-width="2" stroke-linejoin="round"/>';
        b += '<line x1="' + (sx - 2) + '" y1="' + (fb - 2) + '" x2="' + (sx - 34) + '" y2="' + (fb + 22) + '" stroke="#555" stroke-width="1"/>';
        b += '<text x="' + (sx - 36) + '" y="' + (fb + 30) + '" font-size="18" fill="#555" text-anchor="end">small chamfer</text>';
      }
      b += '<rect x="' + (sx + vt * s2) + '" y="' + sy + '" width="' + (PINE_W * s2) + '" height="' + (PINE_T * s2) + '" fill="#f3e3c3" stroke="#8a6a2f" stroke-width="1.5"/>';
      if (t.buildDown) {
        // Andrew 20 Dec: Oversized Valance Build Down = the 7 1/4" oversize valance,
        // two 2x4s (1 1/2" x 3 1/2") stacked flat under the pine, behind the face
        for (var j = 0; j < 2; j++) b += '<rect x="' + (sx + vt * s2) + '" y="' + (sy + (PINE_T + 1.5 * j) * s2) + '" width="' + (3.5 * s2) + '" height="' + (1.5 * s2) + '" fill="#e9d2a6" stroke="#8a6a2f" stroke-width="1.5"/>';
        b += '<text x="' + (sx + (vt + 3.5) * s2 + 6) + '" y="' + (sy + (PINE_T + 1.5) * s2 + 5) + '" font-size="18" fill="#6b4f1d" font-weight="700">2 x 2x4</text>';
      }
      if (stopFace) {
        // too short for a dimension line: the height is written beside it
        b += '<text x="' + (sx - 10) + '" y="' + (sy + vh * s2 / 2 + 7) + '" font-size="19" font-weight="700" fill="#d00000" text-anchor="end">' + FR(vh) + '</text>';
      } else b += dim(sx - 12, sy, sx - 12, sy + vh * s2, FR(vh), { size: 19, bold: true, noScale: true });
      var dy = stopFace ? fb + 52 : Math.max(sy + (PINE_T + (t.buildDown ? 3 : 0)) * s2 + 40, fb + 36);
      b += dim(sx + vt * s2, dy, sx + (vt + PINE_W) * s2, dy, '3 1/2"', { size: 18, bold: true, noScale: true });
      b += '<text x="' + (sx + (vt + PINE_W) * s2 + 6) + '" y="' + (sy + 11) + '" font-size="19" font-weight="700" fill="#d00000">3/4"</text>';
      // face thickness, written beside the bottom of the face, clear of the chamfer line
      b += '<text x="' + (fx2 + 6) + '" y="' + (fb + (stopFace ? 20 : 2)) + '" font-size="19" font-weight="700" fill="#d00000">' + (t.valanceTLabel || FR(vt)) + '</text>';
      var vName = (t.valanceName || 'Valance') + (stopFace ? '' : ' ' + FR(vh) + ' high'), nx = 604, room = 842 - nx;
      var ny = Math.max(dy + 28, fb + 54);
      b += '<text x="' + nx + '" y="' + ny + '" font-size="19" font-weight="700"' + fitW(vName, 19, room) + '>' + esc(vName) + '</text>';
      if (t.valanceNote && !t.buildDown) b += '<text x="' + nx + '" y="' + (ny + 22) + '" font-size="18" fill="#555"' + fitW(t.valanceNote, 18, room) + '>' + esc(t.valanceNote) + '</text>';
    }
    // bump stops either side of the doors, to the same scale as the doors
    var bw = Math.max(PINE_T * k, 9), by = first.y + first.h;
    var stop = function (len, side) {
      if (!(len > 0)) return;
      var x = side === 'L' ? first.x - 70 : last.x + last.w + 70 - bw, h = len * k;
      b += '<rect x="' + x + '" y="' + (by - h) + '" width="' + bw + '" height="' + h + '" fill="#f3e3c3" stroke="#8a6a2f" stroke-width="1.5"/>';
      var dx = side === 'L' ? x - 14 : x + bw + 46;   // the label sits left of a vertical line, so keep it off the stop
      b += dim(dx, by - h, dx, by, FR(len), { bold: true, size: 15 });
      b += lbl(x + bw / 2, by + 18, 'BUMP STOP ' + (side === 'L' ? 'LEFT' : 'RIGHT'), 18, 'middle', '#6b4f1d');
      b += lbl(x + bw / 2, by + 37, 'pine 3/4" x 3 1/2"', 17, 'middle', '#6b4f1d');
    };
    stop(t.bumpL, 'L'); stop(t.bumpR, 'R');
    // floor strip under the doors
    if (t.strip > 0) {
      var fy = by + 66, fx = first.x - 70, fw = (last.x + last.w + 70) - fx;
      b += lbl(fx, fy - 10, 'FLOOR STRIP', 18);
      b += '<rect x="' + fx + '" y="' + fy + '" width="' + fw + '" height="10" fill="#fff" stroke="#000" stroke-width="2"/>';
      b += dim(fx, fy + 40, fx + fw, fy + 40, 'FLOOR STRIP ' + FR(t.strip) + (t.stripSize ? ' · ' + t.stripSize : ''), { bold: true, size: 15 });
    }
    return b;
  }

  // Valance, bump stops and floor strip from an Access door line (Andrew 20 Dec).
  // Small valance (4 3/4") for an opening 83" high or less, large (5 1/2") over 83",
  // oversize 7 1/4": sizes from Andrew 20 Dec (the materials tool names differ).
  // Oversized Valance Build Down: ticked in the measurement app (Andrew 20 Dec);
  // Access has no box for it, so the screen passes it in (sql/cut-build-down.sql).
  var VAL_SMALL = 4.75, VAL_LARGE = 5.5, VAL_OVERSIZE = 7.25, VAL_THICK = 0.5;
  function trimFromLine(l, buildDown) {
    var oh = l.open_h || 0, build = !!buildDown;
    var t = { valance: l.valance > 0 ? l.valance : 0, valanceT: VAL_THICK, buildDown: build,
              bumpL: l.bump_stops && l.bump_l > 0 ? l.bump_l : 0, bumpR: l.bump_stops && l.bump_r > 0 ? l.bump_r : 0,
              strip: l.floor_strip ? (l.valance > 0 ? l.valance : (l.open_w || 0)) : 0, stripSize: '1/2" thick' };
    if (build) { t.valanceH = VAL_OVERSIZE; t.valanceName = 'Oversize valance'; t.valanceNote = 'Oversized Valance Build Down'; }
    else if (oh > 83) { t.valanceH = VAL_LARGE; t.valanceName = 'Large valance'; t.valanceNote = 'opening over 83" high'; }
    else { t.valanceH = VAL_SMALL; t.valanceName = 'Small valance'; t.valanceNote = 'opening 83" high or less'; }
    return t;
  }

  // Bifold Top Mini Valance (Andrew 20 Dec): door stop 11 mm x 1 1/4" as the face,
  // narrow part down, pine 1/4" shorter behind it, full opening width.
  function miniValance(openW) {
    return { title: 'MINI VALANCE', valance: openW, valanceH: 1.25, valanceT: 0.4331, valanceTLabel: '11 mm', face: 'stop',
             valanceName: 'Door stop 11 mm x 1 1/4"', valanceNote: 'top mini valance, narrow part down' };
  }

  // Pivot (and barn) cut down from a blank (o.blankW): half off each edge.
  function pivotCuts(n, blankW, finW) {
    var off = Math.max(0, blankW - finW), cuts = [];
    for (var i = 0; i < n; i++) cuts.push({ left: off / 2, right: off / 2 });   // Andrew 22 Dec: pivots are always trimmed on both edges
    return cuts;
  }
  function pivot(o) {
    var n = o.doors || 1, cut = o.blankW > o.panelW + 1e-6;
    var widths = []; for (var i = 0; i < n; i++) widths.push(cut ? o.blankW : o.panelW);
    var letters = o.letters || 'ABCD'.slice(0, n).split('');
    var cuts = cut ? pivotCuts(n, o.blankW, o.panelW) : null;
    var L = layout(widths, o.height, 3, cut ? { w: 720, h: 500, y: 365 } : null);
    var b = DEFS;
    L.boxes.forEach(function (bx, i) {
      var k = L.k, c = cuts ? cuts[i] : { left: 0, right: 0 };
      var fx = bx.x + (c.left > 0 ? Math.max(c.left * k, 6) : 0), fw = bx.w - (c.left > 0 ? Math.max(c.left * k, 6) : 0) - (c.right > 0 ? Math.max(c.right * k, 6) : 0);
      if (cut) b += '<rect x="' + bx.x + '" y="' + bx.y + '" width="' + bx.w + '" height="' + bx.h + '" fill="none" stroke="#999" stroke-dasharray="5 4"/>';
      if (c.left > 0) b += '<rect x="' + bx.x + '" y="' + bx.y + '" width="' + (fx - bx.x) + '" height="' + bx.h + '" fill="url(#hatch)" stroke="#d00000"/>';
      if (c.right > 0) b += '<rect x="' + (fx + fw) + '" y="' + bx.y + '" width="' + (bx.x + bx.w - fx - fw) + '" height="' + bx.h + '" fill="url(#hatch)" stroke="#d00000"/>';
      b += '<rect x="' + fx + '" y="' + bx.y + '" width="' + fw + '" height="' + bx.h + '" fill="#f4f7fb" stroke="#000" stroke-width="2"/>';
      b += '<text x="' + (fx + fw / 2) + '" y="' + (bx.y + bx.h / 2) + '" font-size="64" font-weight="800" fill="#c9d3e0" text-anchor="middle">' + letters[i] + '</text>';
      if (cut) {
        b += offTop(bx, c, fx, fw);
      }
      b += dim(fx, bx.y - 18, fx + fw, bx.y - 18, frac(o.panelW), { bold: true, size: 16 });
      if (cut) b += firstCut(bx, c, fx, o.blankW);
    });
    var first = L.boxes[0];
    b += dim(first.x - 26, first.y, first.x - 26, first.y + first.h, frac(o.height) + ' finished height', { bold: true, size: 16 });
    if (cut) b += checkNote(first.y + first.h + 84, o.blankW);
    b += '<text x="40" y="1010" font-size="21" font-weight="700">' + esc(o.footer || 'No holes.') + '</text>';
    return sheet(o, b);
  }

  // Barn and pocket: finished panel sizes only, like pivot.
  function plain(o) { o.footer = o.footer || 'Finished size.'; return pivot(o); }

  // Bifold numbers from an Access door line (Andrew 18 Dec 2026): a set comes
  // 1/2" under its nominal width (each panel 1/4" under) and 1" under its
  // nominal height (an 80 is 79 high, made for an 80 1/2 opening). What
  // comes off is the nominal less the opening, from the width and the height.
  function bifoldFromLine(l) {
    var q = Math.max(1, Math.round(l.qty || 1));
    var nominalW = (l.order_w || 0) * q, nominalH = l.order_h || 0;
    if (!(nominalW > 0) || !(nominalH > 0) || !(l.open_w > 0)) return null;
    var factoryW = nominalW - 0.5 * q, factoryH = nominalH - 1;
    var offW = Math.max(0, nominalW - l.open_w);
    var offH = l.open_h > 0 ? up16(Math.max(0, nominalH + 0.5 - l.open_h)) : 0;
    var r = bifoldCuts(q * 2, nominalW, Math.min(nominalW, l.open_w));
    var panelW = factoryW / (q * 2);
    return { q: q, panels: q * 2, nominalW: nominalW, factoryW: factoryW, openingW: Math.min(nominalW, l.open_w),
             offW: offW, offH: offH, height: factoryH - offH, finalW: factoryW - r.shown, heavy: r.heavy,
             panelW: r.cuts.map(function (c) { return panelW - c.left - c.right; }), cuts: r };
  }

  // Astragal note for double doors, from the Prodim PDF's Astragal value
  function astragalNote(v) {
    if (v == null || isNaN(v)) return null;
    if (Math.abs(v) < 0.001) return 'FLAT ASTRAGAL';
    var sizes = [[0.25, '1/4"'], [0.375, '3/8"'], [0.5, '1/2"'], [0.625, '5/8"']];
    var best = sizes.reduce(function (a, s) { return Math.abs(s[0] - v) < Math.abs(a[0] - v) ? s : a; });
    return best[1] + ' T-ASTRAGAL REQUIRED';
  }

  root.GidcDrawings = { frac: frac, frac16: frac16, bifoldCuts: bifoldCuts, bifold: bifold, bypass: bypass, pivot: pivot, plain: plain, bifoldFromLine: bifoldFromLine, trimFromLine: trimFromLine, miniValance: miniValance, astragalNote: astragalNote };
})(typeof window !== 'undefined' ? window : globalThis);
