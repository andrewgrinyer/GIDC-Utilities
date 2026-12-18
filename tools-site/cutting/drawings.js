/* GIDC cutting screen: our own shop drawings for bifold, bypass and pivot
   doors (swing doors use the Prodim PDF). One letter page per opening, drawn
   as SVG, every panel to scale, finished panel width and height on every
   panel. Rules from Andrew, 18 Dec 2026:
   - Bifold: no holes. Single = A B, double = A B C D, all on one page.
     Taking off up to 1 inch (2 inch on a double): all of it from the outside
     edges, half off the left of A and half off the right of the last panel.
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
  function frac(v, unit) {
    unit = unit === undefined ? '"' : unit;
    var neg = v < 0; v = Math.abs(v);
    var s = Math.round(v * 16), whole = Math.floor(s / 16), n = s % 16, d = 16;
    while (n && n % 2 === 0) { n /= 2; d /= 2; }
    var out = (whole ? String(whole) : '') + (n ? (whole ? ' ' : '') + n + '/' + d : '');
    return (neg ? '-' : '') + (out || '0') + unit;
  }

  // How much comes off each edge of each bifold panel.
  // blankW = width of the stock blank(s) together, finishedW = the finished bifold.
  function bifoldCuts(panels, blankW, finishedW) {
    var off = Math.max(0, blankW - finishedW);
    var limit = panels === 4 ? 2 : 1;
    var cuts = [];
    for (var i = 0; i < panels; i++) cuts.push({ left: 0, right: 0 });
    if (off <= limit + 1e-9) {
      cuts[0].left = off / 2; cuts[panels - 1].right = off / 2;
    } else {
      var e = off / (panels * 2);
      cuts.forEach(function (c) { c.left = e; c.right = e; });
    }
    return { off: off, limit: limit, cuts: cuts, outsideOnly: off <= limit + 1e-9 };
  }

  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); }

  // Sheet: 850 x 1100 (letter at 100 per inch)
  function sheet(o, body) {
    var h = '';
    h += '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 850 1100" width="850" height="1100" font-family="Segoe UI, Arial, sans-serif">';
    h += '<rect width="850" height="1100" fill="#fff"/>';
    h += '<text x="40" y="60" font-size="20" font-weight="700">Prj. Name:</text><text x="190" y="60" font-size="20" font-weight="700">' + esc(o.project) + '</text>';
    h += '<text x="40" y="84" font-size="13">Job ' + esc(o.job) + '   ·   Cut ' + esc(o.cutDate) + '</text>';
    h += '<text x="810" y="60" font-size="18" font-weight="700" fill="#8b1a1a" text-anchor="end">GRINYER</text>';
    h += '<text x="40" y="130" font-size="20" font-weight="700">Door Name:</text><text x="190" y="130" font-size="20" font-weight="700">' + esc(o.doorName) + '</text>';
    h += '<text x="40" y="152" font-size="13">Location</text><text x="190" y="152" font-size="13">' + esc(o.location) + '</text>';
    h += '<text x="40" y="170" font-size="13">Blank Door</text><text x="190" y="170" font-size="13">' + esc(o.blank) + '</text>';
    // the CNC loading banner Andrew asked for on every drawing
    h += '<rect x="40" y="186" width="770" height="44" rx="6" fill="#111"/>';
    h += '<text x="425" y="215" font-size="19" font-weight="700" fill="#ffd400" text-anchor="middle"' + (String(o.banner || '').length * 11 > 750 ? ' textLength="750" lengthAdjust="spacingAndGlyphs"' : '') + '>' + esc(o.banner) + '</text>';
    if (o.bigNote) {
      h += '<rect x="40" y="238" width="770" height="40" rx="6" fill="#c00000"/>';
      h += '<text x="425" y="265" font-size="19" font-weight="700" fill="#fff" text-anchor="middle">' + esc(o.bigNote) + '</text>';
    }
    h += body;
    h += '<text x="40" y="1060" font-size="12" fill="#666">Drawn by the GIDC Cutting screen from Access. Sizes are finished panel sizes.</text>';
    h += '</svg>';
    return h;
  }

  // dimension line with arrows; horizontal if y1==y2
  function dim(x1, y1, x2, y2, label, opts) {
    opts = opts || {};
    var col = opts.color || '#d00000', h = '';
    var horiz = Math.abs(y1 - y2) < 0.01;
    h += '<line x1="' + x1 + '" y1="' + y1 + '" x2="' + x2 + '" y2="' + y2 + '" stroke="' + col + '" stroke-width="1.3" marker-start="url(#a)" marker-end="url(#a)"/>';
    var fs = opts.size || 15;
    if (horiz) h += '<text x="' + ((x1 + x2) / 2) + '" y="' + (y1 - 6) + '" font-size="' + fs + '" fill="' + col + '" text-anchor="middle" font-weight="' + (opts.bold ? 700 : 400) + '">' + esc(label) + '</text>';
    else h += '<text transform="translate(' + (x1 - 7) + ',' + ((y1 + y2) / 2) + ') rotate(-90)" font-size="' + fs + '" fill="' + col + '" text-anchor="middle" font-weight="' + (opts.bold ? 700 : 400) + '">' + esc(label) + '</text>';
    return h;
  }
  var DEFS = '<defs><marker id="a" viewBox="0 0 10 10" refX="5" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0,1 L9,5 L0,9 z" fill="#d00000"/></marker>' +
             '<pattern id="hatch" width="6" height="6" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><rect width="6" height="6" fill="#ffe0e0"/><line x1="0" y1="0" x2="0" y2="6" stroke="#d00000" stroke-width="2"/></pattern></defs>';

  // Lay panels out to scale inside the drawing box (x 70..800, y 330..980)
  function layout(widths, height, gapIn) {
    var total = widths.reduce(function (a, b) { return a + b; }, 0) + gapIn * (widths.length - 1);
    var k = Math.min(700 / total, 500 / height);
    var x = 425 - total * k / 2, y = 380;
    var boxes = widths.map(function (w) { var b = { x: x, y: y, w: w * k, h: height * k }; x += (w + gapIn) * k; return b; });
    return { k: k, boxes: boxes };
  }

  function bifold(o) {
    // o: panels 2|4, nominalW (factory size, all units together: 30, or 72 for
    // two 36s), factoryW (their real width out of the box: the factory has
    // already taken the tolerance off so a 30 fits a 30 opening, Andrew 18 Dec),
    // openingW, height (finished). Off = nominal minus the opening.
    var n = o.panels, letters = 'ABCD'.slice(0, n).split('');
    var r = bifoldCuts(n, o.nominalW, o.openingW);
    var facP = o.factoryW / n;
    var fin = r.cuts.map(function (c) { return facP - c.left - c.right; });
    var finalW = o.factoryW - r.off;
    var L = layout(fin.map(function () { return facP; }), o.height, n === 4 ? 2.5 : 3);
    var b = DEFS;
    L.boxes.forEach(function (bx, i) {
      var c = r.cuts[i], k = L.k;
      b += '<rect x="' + bx.x + '" y="' + bx.y + '" width="' + bx.w + '" height="' + bx.h + '" fill="none" stroke="#999" stroke-dasharray="5 4"/>';
      if (c.left > 0) b += '<rect x="' + bx.x + '" y="' + bx.y + '" width="' + Math.max(c.left * k, 3) + '" height="' + bx.h + '" fill="url(#hatch)" stroke="#d00000"/>';
      if (c.right > 0) b += '<rect x="' + (bx.x + bx.w - Math.max(c.right * k, 3)) + '" y="' + bx.y + '" width="' + Math.max(c.right * k, 3) + '" height="' + bx.h + '" fill="url(#hatch)" stroke="#d00000"/>';
      var fx = bx.x + Math.max(c.left * k, c.left ? 3 : 0), fw = bx.w - Math.max(c.left * k, c.left ? 3 : 0) - Math.max(c.right * k, c.right ? 3 : 0);
      b += '<rect x="' + fx + '" y="' + bx.y + '" width="' + fw + '" height="' + bx.h + '" fill="#f4f7fb" stroke="#000" stroke-width="2"/>';
      b += '<text x="' + (fx + fw / 2) + '" y="' + (bx.y + bx.h / 2) + '" font-size="64" font-weight="800" fill="#c9d3e0" text-anchor="middle" dominant-baseline="middle">' + letters[i] + '</text>';
      if (o.pins && o.pins.indexOf(letters[i]) >= 0) b += '<text x="' + (fx + fw / 2) + '" y="' + (bx.y + 22) + '" font-size="13" text-anchor="middle" fill="#333">PIN</text>';
      b += '<text x="' + (bx.x + bx.w / 2) + '" y="' + (bx.y - 46) + '" font-size="12" fill="#666" text-anchor="middle">factory ' + frac(facP) + '</text>';
      b += dim(fx, bx.y - 18, fx + fw, bx.y - 18, frac(fin[i]), { bold: true, size: 16 });
      if (c.left > 0) b += '<text x="' + (bx.x + 4) + '" y="' + (bx.y + bx.h + 20) + '" font-size="13" fill="#d00000" font-weight="700">' + frac(c.left) + ' off</text>';
      if (c.right > 0) b += '<text x="' + (bx.x + bx.w - 4) + '" y="' + (bx.y + bx.h + (c.left > 0 ? 38 : 20)) + '" font-size="13" fill="#d00000" font-weight="700" text-anchor="end">' + frac(c.right) + ' off</text>';
    });
    var first = L.boxes[0], last = L.boxes[L.boxes.length - 1];
    b += dim(first.x - 26, first.y, first.x - 26, first.y + first.h, frac(o.height) + ' finished height', { bold: true, size: 16 });
    // the final bifold width, big, under the panels (nothing else sits there)
    var y = first.y + first.h + 50;
    b += '<rect x="40" y="' + y + '" width="770" height="44" rx="6" fill="#e8f1ff" stroke="#0050c8"/>';
    b += '<text x="425" y="' + (y + 29) + '" font-size="21" font-weight="800" fill="#0050c8" text-anchor="middle">FINAL BIFOLD WIDTH ' + frac(finalW) + '   (' + n + ' panels at ' + frac(fin[0]) + ')</text>';
    var how = r.off <= 0 ? 'Opening ' + frac(o.openingW) + ' fits the factory ' + frac(o.nominalW) + ' bifold. Nothing comes off the width.' :
      r.outsideOnly ? 'Opening ' + frac(o.openingW) + ', factory ' + frac(o.nominalW) + ': ' + frac(r.off) + ' off (' + frac(r.limit) + ' or less), ' + frac(r.off / 2) + ' off the left of A and ' + frac(r.off / 2) + ' off the right of ' + letters[n - 1] + '.' :
      'Opening ' + frac(o.openingW) + ', factory ' + frac(o.nominalW) + ': ' + frac(r.off) + ' off (more than ' + frac(r.limit) + '), ' + frac(r.cuts[0].left) + ' off both edges of every panel.';
    b += '<text x="40" y="' + (y + 74) + '" font-size="15" font-weight="700">' + esc(how) + '</text>';
    if (o.factoryH) b += '<text x="40" y="' + (y + 96) + '" font-size="15" font-weight="700">' + esc(o.offH > 0
      ? 'Height: factory ' + frac(o.factoryH) + ', ' + frac(o.offH) + ' off, finished ' + frac(o.height) + '.'
      : 'Height: factory ' + frac(o.factoryH) + ', nothing off.') + '</text>';
    return sheet(o, b);
  }

  function bypass(o) {
    // o: doors 2|3|4, panelW, height, finger: 'Round'|'Square'|null
    var n = o.doors, letters = o.letters || 'ABCDEFGH'.slice(0, n).split('');
    var L = layout(letters.map(function () { return o.panelW; }), o.height, 3);
    var b = DEFS, k = L.k;
    L.boxes.forEach(function (bx, i) {
      b += '<rect x="' + bx.x + '" y="' + bx.y + '" width="' + bx.w + '" height="' + bx.h + '" fill="#f4f7fb" stroke="#000" stroke-width="2"/>';
      b += '<text x="' + (bx.x + bx.w / 2) + '" y="' + (bx.y + bx.h / 2 - 60) + '" font-size="64" font-weight="800" fill="#c9d3e0" text-anchor="middle">' + letters[i] + '</text>';
      b += dim(bx.x, bx.y - 18, bx.x + bx.w, bx.y - 18, frac(o.panelW), { bold: true, size: 16 });
      var middle = n === 3 && i === 1;
      // one finger pull hole: 2 1/8 bore, centre 36 up, 2 3/8 in from the edge
      var hole = function (leftEdge, kind, vxAt, dimV) {
        var cx = leftEdge ? bx.x + 2.375 * k : bx.x + bx.w - 2.375 * k;
        var cy = bx.y + bx.h - 36 * k, rr = Math.max(2.125 / 2 * k, 5);
        if (kind === 'Square') b += '<rect x="' + (cx - rr) + '" y="' + (cy - rr) + '" width="' + 2 * rr + '" height="' + 2 * rr + '" fill="#fff" stroke="#0050c8" stroke-width="2.5"/>';
        else b += '<circle cx="' + cx + '" cy="' + cy + '" r="' + rr + '" fill="#fff" stroke="#0050c8" stroke-width="2.5"/>';
        var ex = leftEdge ? bx.x : bx.x + bx.w;
        b += '<line x1="' + ex + '" y1="' + (cy + 26) + '" x2="' + cx + '" y2="' + (cy + 26) + '" stroke="#0050c8" stroke-width="1.2"/>';
        b += '<text x="' + (leftEdge ? ex + 4 : ex - 4) + '" y="' + (cy + 44 + (middle && !leftEdge ? 16 : 0)) + '" font-size="13" fill="#0050c8" text-anchor="' + (leftEdge ? 'start' : 'end') + '">2 3/8" to centre</text>';
        var vx = bx.x + bx.w * vxAt;
        b += '<line x1="' + cx + '" y1="' + cy + '" x2="' + vx + '" y2="' + cy + '" stroke="#0050c8" stroke-dasharray="3 3"/>';
        if (dimV) {
          b += '<line x1="' + vx + '" y1="' + cy + '" x2="' + vx + '" y2="' + (bx.y + bx.h) + '" stroke="#0050c8" stroke-width="1.2"/>';
          b += '<text transform="translate(' + (vx - 6) + ',' + (cy + (bx.y + bx.h - cy) / 2) + ') rotate(-90)" font-size="13" fill="#0050c8" text-anchor="middle">36" to centre</text>';
        }
      };
      var under = function (txt, col) { b += '<text x="' + (bx.x + bx.w / 2) + '" y="' + (bx.y + bx.h + 22) + '" font-size="13" fill="' + col + '" font-weight="700" text-anchor="middle">' + txt + '</text>'; };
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
        b += '<text x="' + (bx.x + bx.w / 2) + '" y="' + (bx.y + bx.h + 22) + '" font-size="13" fill="#555" text-anchor="middle">Middle door: no hole</text>';
      }
    });
    var first = L.boxes[0];
    b += dim(first.x - 26, first.y, first.x - 26, first.y + first.h, frac(o.height) + ' finished height', { bold: true, size: 16 });
    b += '<text x="40" y="1010" font-size="15" font-weight="700">' + esc((o.finger ? 'Finger Pull ' + o.finger + ': 2 1/8" bore, centre 36" from the bottom, 2 3/8" in from the edge.' : (o.midPulls ? 'Middle door only: 2 1/8" bore, centre 36" from the bottom, 2 3/8" in from each edge.' : 'Handle: None. No holes.')) + (o.midPulls ? '  MIDDLE DOOR FINGER PULLS BOTH SIDES.' : '')) + '</text>';
    return sheet(o, b);
  }

  function pivot(o) {
    var widths = []; for (var i = 0; i < (o.doors || 1); i++) widths.push(o.panelW);
    var letters = o.letters || 'ABCD'.slice(0, o.doors || 1).split('');
    var L = layout(widths, o.height, 3);
    var b = DEFS;
    L.boxes.forEach(function (bx, i) {
      b += '<rect x="' + bx.x + '" y="' + bx.y + '" width="' + bx.w + '" height="' + bx.h + '" fill="#f4f7fb" stroke="#000" stroke-width="2"/>';
      b += '<text x="' + (bx.x + bx.w / 2) + '" y="' + (bx.y + bx.h / 2) + '" font-size="64" font-weight="800" fill="#c9d3e0" text-anchor="middle">' + letters[i] + '</text>';
      b += dim(bx.x, bx.y - 18, bx.x + bx.w, bx.y - 18, frac(o.panelW), { bold: true, size: 16 });
    });
    var first = L.boxes[0];
    b += dim(first.x - 26, first.y, first.x - 26, first.y + first.h, frac(o.height) + ' finished height', { bold: true, size: 16 });
    b += '<text x="40" y="1010" font-size="15" font-weight="700">' + esc(o.footer || 'No holes.') + '</text>';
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
    var offH = l.open_h > 0 ? Math.max(0, nominalH + 0.5 - l.open_h) : 0;
    var r = bifoldCuts(q * 2, nominalW, Math.min(nominalW, l.open_w));
    var panelW = factoryW / (q * 2);
    return { q: q, panels: q * 2, nominalW: nominalW, factoryW: factoryW, openingW: Math.min(nominalW, l.open_w),
             offW: offW, offH: offH, height: factoryH - offH, finalW: factoryW - offW,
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

  root.GidcDrawings = { frac: frac, bifoldCuts: bifoldCuts, bifold: bifold, bypass: bypass, pivot: pivot, plain: plain, bifoldFromLine: bifoldFromLine, astragalNote: astragalNote };
})(typeof window !== 'undefined' ? window : globalThis);
