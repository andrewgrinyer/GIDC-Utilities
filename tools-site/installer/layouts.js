/* Installer App install layouts (Tools 3.115, Andrew 22 Dec 2026): "look at
   drawings similar to the cut screen for bifold and bypass doors to get the
   correct installation layouts."

   GidcLayouts.draw(line) takes one door line as the Cutting screen has it
   (cut_orders.lines, through order_detail) and gives back {svg, steps}: a
   front view looking into the opening, with the same numbers Cutting cut
   to (finished panel width and height, valance, bump stops, floor strip,
   finger pull edges A left, B right, C left, D right), and plain steps.
   The step wording is a first draft for Andrew to change. */
(function(root){
  'use strict';
  function frac(v){
    v = +v; if(!isFinite(v) || v <= 0) return '';
    var w = Math.floor(v + 1e-9), r = Math.round((v - w) * 32);
    if(r === 32){ w++; r = 0; } if(!r) return String(w);
    var d = 32; while(r % 2 === 0){ r /= 2; d /= 2; } return (w ? w + ' ' : '') + r + '/' + d;
  }
  function esc(v){ return String(v == null ? '' : v).replace(/[&<>"]/g, function(c){ return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]; }); }
  var W = 360, H = 480;
  var CSS = '<style>.gl-f{fill:#fff;stroke:#17171A;stroke-width:1.6}.gl-b{fill:#f3f3f5;stroke:#17171A;stroke-width:1.6}' +
    '.gl-d{stroke:#C80000;stroke-width:1.2;fill:none}.gl-t{font:700 12px Segoe UI,Arial,sans-serif;fill:#17171A}' +
    '.gl-r{font:700 12px Segoe UI,Arial,sans-serif;fill:#C80000}.gl-s{font:11px Segoe UI,Arial,sans-serif;fill:#6E6E76}</style>';
  function dim(x1, x2, y, label){
    return '<line x1="' + x1 + '" y1="' + y + '" x2="' + x2 + '" y2="' + y + '" class="gl-d"/>' +
      '<line x1="' + x1 + '" y1="' + (y - 6) + '" x2="' + x1 + '" y2="' + (y + 6) + '" class="gl-d"/>' +
      '<line x1="' + x2 + '" y1="' + (y - 6) + '" x2="' + x2 + '" y2="' + (y + 6) + '" class="gl-d"/>' +
      '<text x="' + ((x1 + x2) / 2) + '" y="' + (y + 18) + '" text-anchor="middle" class="gl-r">' + esc(label) + '</text>';
  }
  // Andrew 23 Dec: draw every opening to its true proportions (a 30" x 80"
  // single is narrow), centred, inside a maxW x maxH box under 'top'.
  function fit(ow, oh, maxW, maxH, top){
    if(!(ow > 0 && oh > 0)) return {x0: 180 - maxW / 2, x1: 180 + maxW / 2, bot: top + maxH};
    var k = Math.min(maxW / ow, maxH / oh);
    return {x0: 180 - ow * k / 2, x1: 180 + ow * k / 2, bot: top + oh * k};
  }
  function panelW(l, n){
    var w = +l.cut_w || +l.resized_w || +l.order_w || 0;
    if(w && w > (+l.open_w || 0) * 0.8 && n > 1) w = w / n;            // a whole set width
    return w;
  }
  // Andrew 23 Dec: square finger pulls are drawn square. A square set is square
  // on the room side and round on the closet side; this view is from the room.
  function pullMark(l, x, y){
    if(l.handle_type_id === 7 || /square/i.test(l.handle_type || '')) return '<rect x="' + (x - 6) + '" y="' + (y - 6) + '" width="12" height="12" fill="none" stroke="#17171A" stroke-width="1.6"/>';
    return '<circle cx="' + x + '" cy="' + y + '" r="6" fill="none" stroke="#17171A" stroke-width="1.6"/>';
  }
  // Andrew 23 Dec: every GIDC bypass gets the top valance (GDL ones do not).
  // With no length in Access the drawing and step say so, never a made up size.
  function hasVal(l){ return +l.valance > 0 || !l.gdl; }
  function valLen(l){ return +l.valance > 0 ? frac(l.valance) + '" long' : 'length missing from the order'; }
  var STUD = 'For floor to ceiling doors: after checking level, use a stud finder to locate the screwing points and mark them where they will not be seen.';
  function squarePulls(l){ return l.handle_type_id === 7 || /square/i.test(l.handle_type || ''); }
  var SQ_STEP = ' Square pulls go on the room side; the back ones, on the closet side, are round to cover the unseen part of the handle hole.';
  function squareNote(y){ return '<rect x="70" y="' + (y - 12) + '" width="220" height="17" rx="3" fill="#fff" fill-opacity=".92"/><text x="180" y="' + y + '" text-anchor="middle" class="gl-s">Square pulls in front · round ones on the back</text>'; }
  function finger(l){ return l.handle_type_id === 6 || l.handle_type_id === 7 || /finger/i.test(l.handle_type || ''); }

  function bypass(l){
    var n = Math.max(2, (l.panels || []).length || Math.round(+l.qty) || 2);
    if(n >= 4) return bypassFour(l, n);
    var ow = +l.open_w || 0, oh = +l.open_h || 0, pw = panelW(l, n), ph = +l.cut_h || +l.order_h || 0;
    var top = 78, F = fit(ow, oh, 300, 322, top), x0 = F.x0, x1 = F.x1, bot = F.bot, sc = (x1 - x0) / (ow || 1);
    var dw = pw ? pw * sc : (x1 - x0) / n * 1.05, out = CSS, midY = top + (bot - top) * 0.47, pullY = bot - (bot - top) * 36 / (oh || 80);
    out += '<text x="10" y="18" class="gl-t">FRONT VIEW · LOOKING INTO THE CLOSET</text>';
    if(hasVal(l)) out += '<rect x="' + x0 + '" y="36" width="' + (x1 - x0) + '" height="26" class="gl-f"/><text x="180" y="53" text-anchor="middle" class="' + (+l.valance > 0 ? 'gl-s' : 'gl-r') + '">Valance ' + (+l.valance > 0 ? frac(l.valance) + '" long' : 'length missing') + ' · track under it</text>';
    out += '<line x1="' + x0 + '" y1="70" x2="' + x1 + '" y2="70" stroke="#17171A" stroke-width="4"/>' + (hasVal(l) ? '' : '<text x="' + (x1 - 2) + '" y="64" text-anchor="end" class="gl-s">Track</text>');
    if(l.bump_stops){
      out += '<rect x="' + x0 + '" y="72" width="10" height="' + (bot - 72) + '" fill="#d6c7a8" stroke="#17171A"/>';
      out += '<rect x="' + (x1 - 10) + '" y="72" width="10" height="' + (bot - 72) + '" fill="#d6c7a8" stroke="#17171A"/>';
      out += '<text x="' + (x0 + 2) + '" y="' + (bot + 50) + '" class="gl-s">Bump stop L ' + frac(l.bump_l) + '"</text>';
      out += '<text x="' + (x1 - 2) + '" y="' + (bot + 50) + '" text-anchor="end" class="gl-s">Bump stop R ' + frac(l.bump_r) + '"</text>';
    }
    var inner0 = x0 + (l.bump_stops ? 10 : 0), inner1 = x1 - (l.bump_stops ? 10 : 0);
    var names = ['A', 'B', 'C'], xs = n === 3 ? [inner0, (inner0 + inner1 - dw) / 2, inner1 - dw] : [inner0, inner1 - dw];
    var order = n === 3 ? [0, 2, 1] : [0, 1];   // back doors first, the front one over them
    var rail = n === 3 ? ['Back', 'Back', 'Front'] : ['Back', 'Front'];
    if(n === 3) rail = ['Back', 'Front', 'Back'];
    order.forEach(function(i){
      var cls = rail[i] === 'Front' ? 'gl-b' : 'gl-f', y = rail[i] === 'Front' ? top + 4 : top;
      out += '<rect x="' + xs[i] + '" y="' + y + '" width="' + dw + '" height="' + (bot - y) + '" class="' + cls + '"/>';
      out += '<text x="' + (xs[i] + dw / 2) + '" y="' + midY + '" text-anchor="middle" class="gl-t">' + rail[i].toUpperCase() + ' (' + names[i] + ')</text>';
      if(pw) out += '<text x="' + (xs[i] + dw / 2) + '" y="' + (midY + 17) + '" text-anchor="middle" class="gl-s">' + frac(pw) + '" x ' + frac(ph) + '"</text>';
    });
    if(finger(l)){
      // Cutting's rule: A left, B right, C left, D right; the middle of three has none unless ticked
      var holes = n === 3 ? [[0, 'L'], [2, 'R']] : [[0, 'L'], [1, 'R']];
      holes.forEach(function(h){ var x = h[1] === 'L' ? xs[h[0]] + 12 : xs[h[0]] + dw - 12; out += pullMark(l, x, pullY); });
      if(squarePulls(l)) out += squareNote(pullY + 22);
    }
    var cx = n === 3 ? [(xs[0] + dw + xs[1]) / 2, (xs[1] + dw + xs[2]) / 2] : [(xs[0] + dw + xs[1]) / 2];
    cx.forEach(function(x){ out += '<rect x="' + (x - 14) + '" y="' + (bot - 2) + '" width="28" height="10" rx="2" fill="#C80000"/>' +
      '<line x1="' + x + '" y1="' + (bot + 10) + '" x2="' + x + '" y2="' + (bot + 20) + '" stroke="#C80000" stroke-width="1.5"/>'; });
    out += '<text x="180" y="' + (bot + 32) + '" text-anchor="middle" class="gl-r">Floor Guide' + (cx.length > 1 ? 's' : '') + ' Centred On ' + (cx.length > 1 ? 'Each Overlap' : 'The Overlap') + '</text>';
    if(l.floor_strip) out += '<rect x="' + x0 + '" y="' + (bot + 8) + '" width="' + (x1 - x0) + '" height="5" fill="#9aa5b4"/>';
    if(l.floor_strip) out += '<text x="180" y="' + (bot + 66) + '" text-anchor="middle" class="gl-s">Floor strip (grey) across the opening</text>';
    out += dim(x0, x1, bot + 78, 'Opening ' + frac(ow) + '" x ' + frac(oh) + '"');
    // Andrew 23 Dec: the bypass install steps, in his order.
    var steps = ['Remove the old doors. Check the header for level: the top track may need to be shimmed level.', STUD];
    if(hasVal(l)) steps.push('Install the top valance, ' + valLen(l) + (+l.valance > 0 ? '.' : ': check with the office.'));
    steps.push('Install the track.');
    if(n === 3){
      steps.push('Hang the back doors level: door A to the left wall, door C to the right wall.');
      steps.push('Hang the front door, door B (the middle one), level.');
    } else {
      steps.push('Hang the back door, door A, level to the left wall.');
      steps.push('Hang the front door, door B, level to the right wall.');
    }
    if(l.bump_stops) steps.push('Work out the level location of the bump stops.');
    if(l.bump_stops || l.floor_strip) steps.push('Mark and remove the baseboard.');
    if(l.floor_strip) steps.push('Install the floor strip.');
    if(l.bump_stops) steps.push('Install the bump stops (left ' + frac(l.bump_l) + '", right ' + frac(l.bump_r) + '"): nails at the top and bottom, double sided tape in the middle. Fill the nail holes and touch up with paint.');
    if(finger(l)) steps.push('Install the finger pulls: door A on its left edge, ' + (n === 3 ? 'door C' : 'door B') + ' on its right edge.' + (squarePulls(l) ? SQ_STEP : ''));
    steps.push('Clean and test the doors so they do not ghost (roll open or closed by themselves).');
    var caulk = [hasVal(l) ? 'the valance to the ceiling' : '', l.bump_stops ? 'the bump stops to the walls' : ''].filter(Boolean);
    if(caulk.length) steps.push('Caulk with a tiny bead: ' + caulk.join(' and ') + '.');
    steps.push('Install the floor guide' + (cx.length > 1 ? 's' : '') + ' last, centred where the doors overlap (shown under the doors).');
    return {svg: '<svg viewBox="0 0 ' + W + ' ' + (bot + 104) + '" xmlns="http://www.w3.org/2000/svg">' + out + '</svg>', steps: steps};
  }

  // 4 door bypass (Andrew 23 Dec): A and D on the back track, B and C on the
  // front track. Always two floor guides, between A and B and between C
  // and D, nothing in the middle. A stopper on the top track at the middle
  // keeps A and B on the left half and C and D on the right half.
  function bypassFour(l, n){
    var ow = +l.open_w || 0, oh = +l.open_h || 0, pw = panelW(l, 4), ph = +l.cut_h || +l.order_h || 0;
    var top = 78, F = fit(ow, oh, 300, 322, top), x0 = F.x0, x1 = F.x1, bot = F.bot, sc = (x1 - x0) / (ow || 1), out = CSS;
    var midY = top + (bot - top) * 0.2, pullY = bot - (bot - top) * 36 / (oh || 80);
    var inner0 = x0 + (l.bump_stops ? 10 : 0), inner1 = x1 - (l.bump_stops ? 10 : 0), mid = (inner0 + inner1) / 2;
    var dw = pw ? pw * sc : (inner1 - inner0) / 4 * 1.08;
    out += '<text x="10" y="18" class="gl-t">FRONT VIEW · LOOKING INTO THE CLOSET</text>';
    if(hasVal(l)) out += '<rect x="' + x0 + '" y="36" width="' + (x1 - x0) + '" height="26" class="gl-f"/><text x="180" y="53" text-anchor="middle" class="' + (+l.valance > 0 ? 'gl-s' : 'gl-r') + '">Valance ' + (+l.valance > 0 ? frac(l.valance) + '" long' : 'length missing') + ' · track under it</text>';
    out += '<line x1="' + x0 + '" y1="70" x2="' + x1 + '" y2="70" stroke="#17171A" stroke-width="4"/>' + (hasVal(l) ? '' : '<text x="' + (x1 - 2) + '" y="64" text-anchor="end" class="gl-s">Track</text>');
    if(l.bump_stops){
      out += '<rect x="' + x0 + '" y="72" width="10" height="' + (bot - 72) + '" fill="#d6c7a8" stroke="#17171A"/>';
      out += '<rect x="' + (x1 - 10) + '" y="72" width="10" height="' + (bot - 72) + '" fill="#d6c7a8" stroke="#17171A"/>';
      out += '<text x="' + (x0 + 2) + '" y="' + (bot + 50) + '" class="gl-s">Bump stop L ' + frac(l.bump_l) + '"</text>';
      out += '<text x="' + (x1 - 2) + '" y="' + (bot + 50) + '" text-anchor="end" class="gl-s">Bump stop R ' + frac(l.bump_r) + '"</text>';
    }
    var xs = {A: inner0, B: mid - dw, C: mid, D: inner1 - dw};
    [['A', 'Back'], ['D', 'Back'], ['B', 'Front'], ['C', 'Front']].forEach(function(d){
      var front = d[1] === 'Front', y = front ? top + 4 : top, x = xs[d[0]];
      out += '<rect x="' + x + '" y="' + y + '" width="' + dw + '" height="' + (bot - y) + '" class="' + (front ? 'gl-b' : 'gl-f') + '"/>';
      // back doors: label the part the front doors do not cover
      var lx = front ? x + dw / 2 : (d[0] === 'A' ? (inner0 + xs.B) / 2 : (xs.C + dw + inner1) / 2);
      out += '<text x="' + lx + '" y="' + (front ? midY + 40 : midY) + '" text-anchor="middle" class="gl-t">' + d[1].toUpperCase() + ' (' + d[0] + ')</text>';
      if(pw) out += '<text x="' + lx + '" y="' + (front ? midY + 56 : midY + 16) + '" text-anchor="middle" class="gl-s">' + frac(pw) + '" x ' + frac(ph) + '"</text>';
    });
    // the stopper at the middle of the top track
    out += '<rect x="' + (mid - 5) + '" y="62" width="10" height="14" fill="#C80000"/><text x="' + mid + '" y="' + (hasVal(l) ? 31 : 58) + '" text-anchor="middle" class="gl-r">Stopper At The Middle</text>';
    if(finger(l)){
      [['A', 'L'], ['B', 'R'], ['C', 'L'], ['D', 'R']].forEach(function(h){ var x = h[1] === 'L' ? xs[h[0]] + 12 : xs[h[0]] + dw - 12;
        out += pullMark(l, x, pullY); });
      if(squarePulls(l)) out += squareNote(pullY + 22);
    }
    var g1 = (xs.A + dw + xs.B) / 2, g2 = (xs.C + dw + xs.D) / 2;
    [g1, g2].forEach(function(x){ out += '<rect x="' + (x - 14) + '" y="' + (bot - 2) + '" width="28" height="10" rx="2" fill="#C80000"/>' +
      '<line x1="' + x + '" y1="' + (bot + 10) + '" x2="' + x + '" y2="' + (bot + 20) + '" stroke="#C80000" stroke-width="1.5"/>'; });
    out += '<text x="180" y="' + (bot + 32) + '" text-anchor="middle" class="gl-r">Floor Guides A/B And C/D · None In The Middle</text>';
    if(l.floor_strip){ out += '<rect x="' + x0 + '" y="' + (bot + 8) + '" width="' + (x1 - x0) + '" height="5" fill="#9aa5b4"/>';
      out += '<text x="180" y="' + (bot + 66) + '" text-anchor="middle" class="gl-s">Floor strip (grey) across the opening</text>'; }
    out += dim(x0, x1, bot + 78, 'Opening ' + frac(ow) + '" x ' + frac(oh) + '"');
    var steps = ['Remove the old doors. Check the header for level: the top track may need to be shimmed level.', STUD];
    if(hasVal(l)) steps.push('Install the top valance, ' + valLen(l) + (+l.valance > 0 ? '.' : ': check with the office.'));
    steps.push('Install the track.', 'Fit the stopper in the top track at the middle, so A and B stay on the left half and C and D on the right half.',
      'Hang the back doors level: door A to the left wall, door D to the right wall.',
      'Hang the front doors level: door B on the left half, door C on the right half.');
    if(l.bump_stops) steps.push('Work out the level location of the bump stops.');
    if(l.bump_stops || l.floor_strip) steps.push('Mark and remove the baseboard.');
    if(l.floor_strip) steps.push('Install the floor strip.');
    if(l.bump_stops) steps.push('Install the bump stops (left ' + frac(l.bump_l) + '", right ' + frac(l.bump_r) + '"): nails at the top and bottom, double sided tape in the middle. Fill the nail holes and touch up with paint.');
    if(finger(l)) steps.push('Install the finger pulls: door A on its left edge, B on its right edge, C on its left edge, D on its right edge.' + (squarePulls(l) ? SQ_STEP : ''));
    steps.push('Clean and test the doors so they do not ghost (roll open or closed by themselves).');
    var caulk = [hasVal(l) ? 'the valance to the ceiling' : '', l.bump_stops ? 'the bump stops to the walls' : ''].filter(Boolean);
    if(caulk.length) steps.push('Caulk with a tiny bead: ' + caulk.join(' and ') + '.');
    steps.push('Install the two floor guides last: one where A and B overlap, one where C and D overlap. Nothing in the middle.');
    return {svg: '<svg viewBox="0 0 ' + W + ' ' + (bot + 104) + '" xmlns="http://www.w3.org/2000/svg">' + out + '</svg>', steps: steps};
  }

  function bifold(l){
    var n = (l.panels || []).length || ((+l.open_w || 0) > 40 ? 4 : 2);
    var ow = +l.open_w || 0, oh = +l.open_h || 0, pw = panelW(l, n), ph = +l.cut_h || +l.order_h || 0;
    var top = 74, F = fit(ow, oh, 312, 320, top), x0 = F.x0, x1 = F.x1, bot = F.bot, out = CSS, gap = n === 4 ? 4 : 0;
    var each = ((x1 - x0) - gap) / n, names = ['A', 'B', 'C', 'D'];
    out += '<text x="10" y="18" class="gl-t">FRONT VIEW · DOORS CLOSED</text>';
    out += '<rect x="' + x0 + '" y="40" width="' + (x1 - x0) + '" height="10" fill="#17171A"/>';
    out += '<text x="180" y="66" text-anchor="middle" class="gl-s">Top track ' + frac(ow) + '"' + (l.mini_valance ? ' · top mini valance over it' : '') + '</text>';
    if(l.mini_valance) out += '<rect x="' + (x0 - 4) + '" y="30" width="' + (x1 - x0 + 8) + '" height="16" class="gl-f"/><text x="180" y="42" text-anchor="middle" class="gl-s">' + (x1 - x0 < 230 ? 'Mini valance ' + frac(ow) + '"' : 'Top mini valance ' + frac(ow) + '" (full opening)') + '</text>';
    for(var i = 0; i < n; i++){
      var x = x0 + i * each + (n === 4 && i >= 2 ? gap : 0);
      out += '<rect x="' + x + '" y="' + top + '" width="' + each + '" height="' + (bot - top) + '" class="gl-f"/>';
      out += '<text x="' + (x + each / 2) + '" y="' + (top + 76) + '" text-anchor="middle" class="gl-t">' + names[i] + '</text>';
    }
    var pins = [x0 + 9]; if(n === 4) pins.push(x1 - 9); else pins.push(null);
    pins.forEach(function(px){ if(px == null) return;
      out += '<circle cx="' + px + '" cy="' + (top + 8) + '" r="4" fill="#C80000"/><circle cx="' + px + '" cy="' + (bot - 8) + '" r="4" fill="#C80000"/>';
      out += '<rect x="' + (px - 9) + '" y="' + bot + '" width="18" height="9" fill="#C80000"/>'; });
    if(n === 2) out += '<circle cx="' + (x0 + 2 * each - 9) + '" cy="' + (top + 8) + '" r="4" fill="#2563eb"/>';
    else { out += '<circle cx="' + (x0 + 2 * each - 9) + '" cy="' + (top + 8) + '" r="4" fill="#2563eb"/><circle cx="' + (x0 + 2 * each + gap + 9) + '" cy="' + (top + 8) + '" r="4" fill="#2563eb"/>'; }
    // Knobs (Andrew 23 Dec): on the LEAD door (B, and C on doubles), on its
    // hinge side (the edge hinged to the pivot door), 36" up from the bottom
    // of the door; centred on the stile on a door with a pattern, 2" in from
    // that edge on a flat door.
    var styles = (l.panels || []).map(function(p){ return p.style || ''; }).concat([l.style || '']).join(' ');
    var flat = /flat|slab|plain|smooth|mirror/i.test(styles) && !/shaker|panel|raised|recess|groove|v-?groove|bead/i.test(styles);
    var inch = pw ? each / pw : each / 15, kh = ph || 79, ky = bot - (bot - top) * 36 / kh, kin = (flat ? 2 : 1.75) * inch;
    var knobAt = [x0 + each + kin]; if(n === 4) knobAt.push(x0 + 3 * each + gap - kin);
    if(!flat) [x0 + each, x0 + 3 * each + gap].slice(0, n === 4 ? 2 : 1).forEach(function(ex, k){
      var sx = k === 0 ? ex : ex - 3.5 * inch;   // a 3 1/2" stile, shown for reference
      out += '<rect x="' + sx + '" y="' + top + '" width="' + (3.5 * inch) + '" height="' + (bot - top) + '" fill="none" stroke="#9a9aa2" stroke-dasharray="3 3"/>'; });
    knobAt.forEach(function(kx){ out += '<circle cx="' + kx + '" cy="' + ky + '" r="6" fill="#17171A"/>'; });
    var kx0 = knobAt[0];
    out += '<line x1="' + (kx0 + 14) + '" y1="' + ky + '" x2="' + (kx0 + 14) + '" y2="' + bot + '" class="gl-d"/>' +
      '<line x1="' + (kx0 + 8) + '" y1="' + ky + '" x2="' + (kx0 + 20) + '" y2="' + ky + '" class="gl-d"/><line x1="' + (kx0 + 8) + '" y1="' + bot + '" x2="' + (kx0 + 20) + '" y2="' + bot + '" class="gl-d"/>' +
      '<text x="' + (kx0 + 18) + '" y="' + (ky + (bot - ky) / 2) + '" class="gl-r">36"</text>' +
      '<text x="' + (kx0 - 14) + '" y="' + (ky - 12) + '" class="gl-r">Knob</text>';
    out += '<text x="10" y="456" class="gl-s"><tspan fill="#17171A">\u25cf</tspan> Knob' + (n === 4 ? 's' : '') + ': 36" up, ' + (flat ? '2" in from the hinge edge' : 'centred on the stile (dotted)') + '</text>';
    out += '<text x="10" y="424" class="gl-s"><tspan fill="#C80000">\u25cf</tspan> Pivot pins and floor bracket' + (n === 4 ? 's (both jambs)' : ' (jamb side)') + '</text>';
    out += '<text x="10" y="440" class="gl-s"><tspan fill="#2563eb">\u25cf</tspan> Guide wheel' + (n === 4 ? 's' : '') + ' in the track</text>';
    out += '<text x="180" y="482" text-anchor="middle" class="gl-r">' + (pw ? 'Each panel ' + frac(pw) + '" x ' + frac(ph) + '" · ' : '') + 'Opening ' + frac(ow) + '" x ' + frac(oh) + '"</text>';
    var steps = ['Top track tight to the head jamb, centred.',
      'Floor bracket' + (n === 4 ? 's' : '') + ' plumb under the top pivot' + (n === 4 ? 's' : '') + '.',
      n === 4 ? 'Hang A and B, then C and D. Set the height at the pivots.' : 'Hang A and B. Set the height at the pivot.',
      n === 4 ? 'Aligners on the back of B and C so the pair closes flush.' : 'B is the lead door (the one that moves along the track).',
      'Knob' + (n === 4 ? 's on the lead doors B and C' : ' on the lead door B') + ', on the hinge side (the edge hinged to ' + (n === 4 ? 'A and D' : 'A') + '), 36" up from the bottom of the door, ' +
        (flat ? '2" in from that edge (flat door).' : 'centred on the stile (door with a pattern).'),
      'Hinged on the other jamb? Same rule, mirrored: always the lead door, on the hinge side.'];
    if(l.mini_valance) steps.push('Top mini valance over the track, full opening width.');
    return {svg: '<svg viewBox="0 0 ' + W + ' ' + (H + 14) + '" xmlns="http://www.w3.org/2000/svg">' + out + '</svg>', steps: steps};
  }

  // Andrew 23 Dec: Oversized Valance Build Down (Quotation Utility tick, 87 1/2"
  // to 91" openings, 84" doors). Order: valance, first 2x4, second 2x4, track,
  // then the normal bypass steps. Plus a section drawing (cut through from the
  // side). Andrew confirmed the drawing 23 Dec.
  function buildDownSection(l){
    var k = 14, x = 190, top = 46, o = CSS + '<style>.gl-q{font:italic 700 11px Segoe UI,Arial,sans-serif;fill:#b06a00}.gl-w{fill:#f2e1bf;stroke:#8a6a2a}</style>';
    o += '<text x="10" y="18" class="gl-t">SECTION · CUT THROUGH THE TOP FROM THE SIDE</text>';
    o += '<rect x="20" y="24" width="320" height="22" fill="#e9e9ec"/><line x1="20" y1="' + top + '" x2="340" y2="' + top + '" stroke="#17171A" stroke-width="2"/><text x="28" y="39" class="gl-s">Header</text>';
    var pw = 3.5 * k, y = top;
    o += '<rect x="' + x + '" y="' + y + '" width="' + pw + '" height="' + (0.75 * k) + '" class="gl-w"/>';
    var lab = function(t, yy, cls){ return '<text x="' + (x - 8) + '" y="' + yy + '" text-anchor="end" class="' + (cls || 'gl-s') + '">' + t + '</text><line x1="' + (x - 6) + '" y1="' + (yy - 4) + '" x2="' + x + '" y2="' + (yy - 4) + '" stroke="#8a6a2a"/>'; };
    o += lab('Valance pine 3/4" x 3 1/2"', y + 10);
    y += 0.75 * k;
    o += '<rect x="' + x + '" y="' + y + '" width="' + pw + '" height="' + (1.5 * k) + '" class="gl-w"/><text x="' + (x + pw / 2) + '" y="' + (y + 15) + '" text-anchor="middle" class="gl-t">1</text>';
    o += lab('First 2x4, 1 1/2" x 3 1/2"', y + 15);
    y += 1.5 * k;
    o += '<rect x="' + x + '" y="' + y + '" width="' + pw + '" height="' + (1.5 * k) + '" class="gl-w"/><text x="' + (x + pw / 2) + '" y="' + (y + 15) + '" text-anchor="middle" class="gl-t">2</text>';
    o += lab('Second 2x4, 1 1/2" x 3 1/2"', y + 15);
    y += 1.5 * k;
    o += '<rect x="' + (x + 4) + '" y="' + y + '" width="' + (pw - 8) + '" height="' + (1.25 * k) + '" fill="#9aa5b4" stroke="#17171A"/>';
    o += lab('Track, under the second 2x4', y + 14);
    var dy = y + 1.25 * k + 3;
    o += '<rect x="' + (x + 10) + '" y="' + dy + '" width="' + (1.375 * k / 2) + '" height="' + (430 - dy) + '" class="gl-f"/>';
    o += '<rect x="' + (x + 26) + '" y="' + (dy + 4) + '" width="' + (1.375 * k / 2) + '" height="' + (430 - dy - 4) + '" class="gl-b"/>';
    o += '<text x="' + (x + 4) + '" y="300" text-anchor="end" class="gl-t">BACK (A)</text><text x="' + (x + 42) + '" y="300" class="gl-t">FRONT (B)</text>';
    // the MDF face, 1/2" thick, 7 1/4" high, small chamfer on the bottom front edge
    var fx = x + pw, fh = 7.25 * k;
    o += '<path d="M' + fx + ' ' + top + ' h' + (0.5 * k) + ' v' + (fh - 4) + ' l-4 4 h' + (-(0.5 * k) + 4) + ' Z" fill="#fff" stroke="#17171A" stroke-width="1.6"/>';
    o += '<text x="' + (fx + 14) + '" y="' + (top + 18) + '" class="gl-s">Valance face</text><text x="' + (fx + 14) + '" y="' + (top + 32) + '" class="gl-s">1/2" MDF</text>';
    o += '<line x1="' + (fx + 26) + '" y1="' + (top + 42) + '" x2="' + (fx + 26) + '" y2="' + (top + fh) + '" class="gl-d"/><text x="' + (fx + 32) + '" y="' + (top + 70) + '" class="gl-r">7 1/4"</text>';
    o += '<text x="' + (fx + 14) + '" y="' + (top + fh + 14) + '" class="gl-s">small chamfer</text>';
    o += '<line x1="20" y1="430" x2="340" y2="430" stroke="#17171A" stroke-width="2"/><text x="28" y="446" class="gl-s">Floor</text>';
    o += '<rect x="' + (x + 12) + '" y="424" width="' + (26) + '" height="6" fill="#C80000"/><text x="' + (x + 50) + '" y="446" class="gl-r">Floor guide</text>';
    o += '<text x="28" y="470" class="gl-s">Inside the closet</text><text x="332" y="470" text-anchor="end" class="gl-s">Room</text>';
    o += '<text x="28" y="488" class="gl-s">Not to scale below the track.</text>';
    return '<svg viewBox="0 0 ' + W + ' 498" xmlns="http://www.w3.org/2000/svg">' + o + '</svg>';
  }
  function buildDown(r, l){
    var len = valLen(l);
    r.svg = r.svg.replace(/Valance ([^"]+)" long · track under it/, 'Oversize valance 7 1/4" high · $1" long').replace('Valance length missing · track under it', 'Oversize valance 7 1/4" high · length missing') + buildDownSection(l);
    var steps = [], done = false;
    r.steps.forEach(function(t){
      if(/^Install the top valance/.test(t)) return;
      if(t === 'Install the track.' && !done){
        done = true;
        steps.push('Install the oversize valance, 7 1/4" high, ' + len + '.',
          'Install the first 2x4 under the valance pine.',
          'Install the second 2x4 under the first one.',
          'Install the track under the second 2x4.');
        return;
      }
      steps.push(t);
    });
    r.steps = steps;
    return r;
  }

  // Top mini valance on a bifold (Cutting rule, Andrew 20 Dec): pine 3/4" x
  // 3 1/2", a 1/4" shorter than the opening, with an 11 mm x 1 1/4" MDF door
  // stop as the face, narrow part down. Track under the pine (Andrew confirmed 23 Dec).
  function miniSection(){
    var k = 16, x = 170, top = 50, o = CSS + '<style>.gl-q{font:italic 700 11px Segoe UI,Arial,sans-serif;fill:#b06a00}.gl-w{fill:#f2e1bf;stroke:#8a6a2a}</style>';
    o += '<text x="10" y="18" class="gl-t">SECTION · CUT THROUGH THE TOP FROM THE SIDE</text>';
    o += '<rect x="20" y="28" width="320" height="22" fill="#e9e9ec"/><line x1="20" y1="' + top + '" x2="340" y2="' + top + '" stroke="#17171A" stroke-width="2"/><text x="28" y="43" class="gl-s">Header</text>';
    var pw = 3.5 * k;
    o += '<rect x="' + x + '" y="' + top + '" width="' + pw + '" height="' + (0.75 * k) + '" class="gl-w"/>';
    o += '<text x="' + (x - 8) + '" y="' + (top + 10) + '" text-anchor="end" class="gl-s">Pine 3/4" x 3 1/2"</text>';
    // door stop face: 11 mm (0.433") thick at the top, thinner at the bottom, 1 1/4" high
    var fx = x + pw, fh = 1.25 * k, ft = 0.433 * k;
    o += '<path d="M' + fx + ' ' + top + ' h' + ft + ' v' + (fh * 0.55) + ' q0 ' + (fh * 0.25) + ' ' + (-ft * 0.45) + ' ' + (fh * 0.45) + ' h' + (-ft * 0.55) + ' Z" fill="#fff" stroke="#17171A" stroke-width="1.6"/>';
    o += '<text x="' + (fx + ft + 8) + '" y="' + (top + 12) + '" class="gl-s">Door stop face</text><text x="' + (fx + ft + 8) + '" y="' + (top + 26) + '" class="gl-s">11 mm x 1 1/4"</text><text x="' + (fx + ft + 8) + '" y="' + (top + 40) + '" class="gl-s">narrow part down</text>';
    var ty = top + 0.75 * k;
    o += '<rect x="' + (x + 8) + '" y="' + ty + '" width="' + (pw - 16) + '" height="' + (0.6 * k) + '" fill="#17171A"/>';
    o += '<text x="' + (x - 8) + '" y="' + (ty + 10) + '" text-anchor="end" class="gl-s">Track under the pine</text>';
    var dy = ty + 0.6 * k + 3, dx = x + pw / 2 - 11;
    o += '<rect x="' + dx + '" y="' + dy + '" width="22" height="' + (300 - dy) + '" class="gl-f"/>';
    o += '<text x="' + (dx - 8) + '" y="200" text-anchor="end" class="gl-t">BIFOLD</text>';
    o += '<line x1="20" y1="300" x2="340" y2="300" stroke="#17171A" stroke-width="2"/><text x="28" y="316" class="gl-s">Floor</text>';
    o += '<text x="28" y="336" class="gl-s">Inside the closet</text><text x="332" y="336" text-anchor="end" class="gl-s">Room</text>';
    o += '<text x="28" y="354" class="gl-s">Not to scale below the track.</text>';
    return '<svg viewBox="0 0 ' + W + ' 364" xmlns="http://www.w3.org/2000/svg">' + o + '</svg>';
  }

  // Swing door install layouts (23 Dec): single swing, double swing dummy and
  // double swing with astragal, Andrew's steps. Not live until he OKs them, so
  // draw() shows them only with l._draft set.
  function swing(l){
    var t = l.type_id, dbl = t === 2 || t === 7 || t === 8, ast = t === 8, dummy = t === 7;
    var sh = l.sheet || {}, hq = +sh.DoorHingeQuantity || 0, hs = sh.DoorHingeSize ? (sh.DoorHingeSize === '3.5' ? '3 1/2' : sh.DoorHingeSize) + '"' : '';
    var rad = +sh.DoorHingeRadius || 0, corner = rad ? frac(rad) + '" radius' : 'square';
    var hn = hq ? (dbl ? Math.round(hq / 2) : hq) : 3, pre = !!l.jamb;
    // Andrew 23 Dec: handles are not always sold. None on the order = no handle
    // marks or steps. Customer Supplied: we still install them, so marks and
    // steps stay, with a "Customer Supplied Handles" label.
    var htype = String(l.handle_type || '').trim(), csH = /customer/i.test(htype), noH = !htype || /^none$/i.test(htype);
    // swing code from the order (Quotation Utility / Final Measure / portal):
    // LI, LO, RI, RO = hinge side LOOKING INTO THE ROOM, then swings In or Out
    var code = String(l.swing_code || '').toUpperCase(), side = code[0] === 'L' ? 'L' : code[0] === 'R' ? 'R' : '', way = code[1] === 'I' ? 'in' : code[1] === 'O' ? 'out' : '';
    var top = 60, F = fit(+l.open_w || 0, +l.open_h || 0, 280, 320, top), x0 = F.x0, x1 = F.x1, bot = F.bot, out = CSS, w = x1 - x0, leaf = dbl ? w / 2 : w;
    out += '<style>.gl-q{font:italic 700 11px Segoe UI,Arial,sans-serif;fill:#b06a00}</style>';
    out += '<text x="10" y="18" class="gl-t">FRONT VIEW · LOOKING INTO THE ROOM</text>';
    if(pre) out += '<rect x="' + (x0 - 10) + '" y="' + (top - 10) + '" width="' + (w + 20) + '" height="' + (bot - top + 10) + '" fill="#d6c7a8" stroke="#17171A"/>';
    else out += '<path d="M' + (x0 - 8) + ' ' + bot + ' V' + (top - 8) + ' H' + (x1 + 8) + ' V' + bot + '" fill="none" stroke="#9a9aa2" stroke-width="6"/>';
    out += '<text x="180" y="' + (top - 16) + '" text-anchor="middle" class="gl-s">' + (pre ? 'Pre hung: door in its own frame' : 'Slab: existing jamb') + '</text>';
    // letters as on the door stickers: doubles A (active) and P (passive)
    var pos = (l.panels || []).map(function(p){ return p.position || ''; });
    var letters = dbl ? [pos[0] || 'A', pos[1] || 'P'] : [pos[0] || 'A'];
    // which leaf is where: on a double the active door sits on the side the code names (my reading)
    var leaves = !dbl ? [{x: x0, hinge: side, name: letters[0], role: ''}]
      : !side ? [{x: x0, hinge: '', name: letters[0], role: 'Active'}, {x: x0 + leaf, hinge: '', name: letters[1], role: 'Passive'}]
      : (side === 'L' ? [{x: x0, hinge: 'L', name: letters[0], role: 'Active'}, {x: x0 + leaf, hinge: 'R', name: letters[1], role: 'Passive'}]
                      : [{x: x0, hinge: 'L', name: letters[1], role: 'Passive'}, {x: x0 + leaf, hinge: 'R', name: letters[0], role: 'Active'}]);
    leaves.forEach(function(lv){
      var x = lv.x, active = lv.role === 'Active';
      out += '<rect x="' + (x + 2) + '" y="' + top + '" width="' + (leaf - 4) + '" height="' + (bot - top - 3) + '" class="gl-f"/>';
      out += '<text x="' + (x + leaf / 2) + '" y="' + (top + 130) + '" text-anchor="middle" class="gl-t">' + lv.name + (dbl ? ' · ' + (dummy ? 'DUMMY' : lv.role.toUpperCase()) : '') + '</text>';
      if(lv.hinge){
        var hx = lv.hinge === 'L' ? x + 2 : x + leaf - 8;
        for(var h = 0; h < hn; h++){ var hy = top + 18 + h * (bot - top - 52) / Math.max(1, hn - 1); out += '<rect x="' + hx + '" y="' + hy + '" width="6" height="16" fill="#C80000"/>'; }
        var kx = lv.hinge === 'L' ? x + leaf - 18 : x + 18, ky = bot - (bot - top) * 36 / 80;
        // Andrew 23 Dec: the passive door of an AST pair gets an inactive (dummy) handle at the same height
        if(!noH) out += '<circle cx="' + kx + '" cy="' + ky + '" r="6" fill="' + (ast && !active ? '#fff' : '#17171A') + '" stroke="#17171A" stroke-width="2"/>';
        if(ast && !active) out += '<rect x="' + (lv.hinge === 'L' ? x + leaf - 14 : x + 6) + '" y="' + (top + 6) + '" width="8" height="16" fill="#2563eb"/>';
      }
    });
    if(!side) out += '<rect x="60" y="226" width="240" height="40" rx="6" fill="#fff" stroke="#C80000"/><text x="180" y="243" text-anchor="middle" class="gl-r">Hinge Side Not On The Order</text><text x="180" y="259" text-anchor="middle" class="gl-r">Check With The Office</text>';
    if(dbl && dummy) out += '<rect x="' + (x0 + leaf - 14) + '" y="' + (top + 4) + '" width="10" height="6" fill="#0a7a3a"/><rect x="' + (x0 + leaf + 4) + '" y="' + (top + 4) + '" width="10" height="6" fill="#0a7a3a"/>';
    if(ast) out += '<rect x="' + (x0 + leaf - 3) + '" y="' + top + '" width="6" height="' + (bot - top - 3) + '" fill="#9aa5b4" stroke="#17171A"/>';
    out += '<line x1="20" y1="' + bot + '" x2="340" y2="' + bot + '" stroke="#17171A" stroke-width="2"/>';
    var ly = bot + 22, li = 0, line = function(t){ out += '<text x="10" y="' + (ly + 16 * li++) + '" class="gl-s">' + t + '</text>'; };
    line('<tspan fill="#C80000">\u25a0</tspan> ' + hn + ' hinges' + (dbl ? ' per door' : '') + (hs ? ', ' + hs + ', ' + corner + ' corners' : ''));
    if(noH) line('No handles on this order');
    else line('<tspan fill="#17171A">\u25cf</tspan> ' + (dummy ? 'Dummy handles, both doors' : ast ? 'Handle on the active door (A) · \u25cb inactive handle on P' : csH ? 'Customer Supplied Handles' : 'Handle, ' + esc(l.handle_type || 'as ordered')));
    if(csH && (dummy || ast)) line('Customer Supplied Handles');
    if(dummy) line('<tspan fill="#0a7a3a">\u25a0</tspan> 2 mag catches at the head, where the doors meet');
    if(ast) line('<tspan fill="#2563eb">\u25a0</tspan> Flush bolt at the top of the passive door (P) · grey = astragal');
    if(side) line('Order: ' + code + ' = hinges ' + (side === 'L' ? 'left' : 'right') + (way ? ', swings ' + way + (way === 'in' ? ' (away from you)' : ' (toward you)') : ''));
    out += '<text x="180" y="' + (ly + 16 * li + 10) + '" text-anchor="middle" class="gl-r">Opening ' + frac(l.open_w) + '" x ' + frac(l.open_h) + '"</text>';
    // Andrew 23 Dec (his steps, in his order). "Added:" = Claude's suggestion for him to keep or drop.
    var D = dbl ? 'doors' : 'door', mags = dummy || (ast && l.mag_catch);
    var steps = [];
    if(!side) steps.push('The hinge side is not on the order. Check with the office before hanging.');
    if(pre) return {svg: '<svg viewBox="0 0 ' + W + ' ' + (ly + 16 * li + 24) + '" xmlns="http://www.w3.org/2000/svg">' + out + '</svg>', steps: steps.concat(['Pre Hung Steps Are Not Ready, Check With The Office.']), added: []};
    steps.push('Added: Confirm the door number on the sticker and the hinge side against the order before taking the old ' + D + ' off.',
      'Remove the old ' + D + '. Score the old paint around the hinges first so it does not chip.',
      'Install the hinges on the new ' + D + ' at the truck, before carrying ' + (dbl ? 'them' : 'it') + ' in.',
      (dbl ? 'Place each door in the opening' : 'Place the new door in the opening') + ': 1 screw in the top hinge, then 1 screw in the bottom hinge.',
      'Check the alignment and shim where needed.',
      'Add the remaining screws.',
      'Recheck the reveal: straight across the top and the same gap width on both sides.');
    if(dbl) steps.push('Check both doors meet at the same height, the top reveals match and both side reveals match.');
    steps.push('Added: Check the ' + D + ' swing' + (dbl ? '' : 's') + ' freely and ' + (dbl ? 'do' : 'does') + ' not rub on the floor or carpet.');
    if(dummy){ if(!noH) steps.push('Install the dummy handles level and square.'); }
    else if(ast){
      if(!noH) steps.push('Install the handle on the active door (A), level and square, and make sure it latches.', 'Install the inactive handle on the passive door (P), level and square with the active handle.');
      steps.push('Install the flush bolt on the passive door (P), then drill and recess its catch plate.');
    }
    else if(!noH) steps.push('Install the handle and make sure it latches.', 'Added: Check the strike lines up with the latch.');
    if(mags) steps.push('Drill and install the mag catches. Do not fill or remove any old ball catch plates: move the magnets so they miss them.');
    steps.push('Added: Touch up any paint chips.', 'Added: Take the photos of both sides.', 'Added: Clean up and take the old ' + D + ' away.');
    // review only: which steps are Claude's additions (the app shows them plain)
    var added = [];
    steps = steps.map(function(x, i){ if(/^Added: /.test(x)){ added.push(i); return x.slice(7); } return x; });
    return {svg: '<svg viewBox="0 0 ' + W + ' ' + (ly + 16 * li + 24) + '" xmlns="http://www.w3.org/2000/svg">' + out + '</svg>', steps: steps, added: added};
  }

  function draw(l){
    if(!l) return {svg: '', steps: []};
    if(l.type_id === 4) return l.build_down && hasVal(l) ? buildDown(bypass(l), l) : bypass(l);
    if([1, 2, 7, 8].indexOf(l.type_id) >= 0) return swing(l);
    if(l.type_id === 3 || l.type_id === 11){ var r = bifold(l); if(l.mini_valance) r.svg += miniSection(); return r; }
    return {svg: '', steps: []};
  }
  var api = {draw: draw, frac: frac};
  if(typeof module !== 'undefined' && module.exports) module.exports = api; else root.GidcLayouts = api;
})(this);
