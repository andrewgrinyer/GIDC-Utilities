/* Installer App: Phase 1 jamb installs (Tools 3.141, Andrew 24 Dec 2026).
   "turn the jamb sheet from the estimate sales tool into an installation
   drawings and documents" and "A jamb takeoff needs to make it into the
   materials list. 3 pieces per opening hinge strike header."

   The source is the Quotation Utility's Door Jamb Take-Off Work Sheet: the
   openings marked Rough Opening, with their jamb width, swing (looking into
   the room) and the Match Existing Hinges tick. The door size and core come
   from the Access order line with the same door number (door numbers are
   permanent). Hinge rules are the sheet's own (measurement app 2.52):
     quantity  up to 84 tall: hollow 2, solid 3. Taller: hollow 3, solid 4.
     size      3" x 1/4" radius; a door thicker than 1 3/8 takes 3 1/2".
     backset   1/4" on every GIDC machined jamb.
     placement top hinge 7" down from the top of the jamb to its top, bottom
               hinge 11" up from the bottom of the jamb to its top, the rest
               evenly between.
   Nothing is assumed: a measurement the sheet does not have is shown as
   missing, in red. Stock pieces (7' or 8') come from jamb_takeoff in SQL. */
(function(root){
  'use strict';
  function frac(v){
    v = +v; if(!isFinite(v) || v <= 0) return '';
    var w = Math.floor(v + 1e-9), r = Math.round((v - w) * 32);
    if(r === 32){ w++; r = 0; } if(!r) return String(w);
    var d = 32; while(r % 2 === 0){ r /= 2; d /= 2; } return (w ? w + ' ' : '') + r + '/' + d;
  }
  function esc(v){ return String(v == null ? '' : v).replace(/[&<>"]/g, function(c){ return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]; }); }
  var SWING = {LO: 'Hinges Left, Swings Out', LI: 'Hinges Left, Swings In', RI: 'Hinges Right, Swings In', RO: 'Hinges Right, Swings Out'};
  var HINGE_NOTE = 'CONFIRM EXISTING HINGE SIZE AND RADIUS PRIOR TO STARTING WORK';
  function isDouble(t){ return /double/i.test(t || ''); }
  function hollow(op, line){
    var c = String((line && line.core) || '').toUpperCase();
    if(/^H|HOLLOW/.test(c)) return true; if(/^S|SOLID/.test(c)) return false;
    return !/1\.75|thick|solid|stile|rail|glass|gdl/i.test(op.product || '');
  }
  /* one opening of the sheet, with its Access line (may be null) */
  function plan(op, line){
    var dbl = isDouble(op.door_type || (line && line.type)), per = dbl ? 2 : 1;
    var dh = line && +line.order_h > 0 ? +line.order_h : (+op.height > 0 ? +op.height : 0);
    var dw = line && +line.order_w > 0 ? +line.order_w : (+op.width > 0 ? +op.width : 0);
    var missing = [];
    if(!(+op.jamb_w > 0)) missing.push('Jamb Width');
    if(!op.swing) missing.push('Swing Direction');
    if(!(+op.open_w > 0) || !(+op.open_h > 0)) missing.push('Rough Opening Size');
    if(!dh) missing.push('Door Height');
    var each = dh ? (dh > 84 ? (hollow(op, line) ? 3 : 4) : (hollow(op, line) ? 2 : 3)) : 0;
    var thick = /1\.75|thick/i.test(op.product || '') || /1 3\/4|1\.75/.test(String((line && line.thick) || ''));
    return {n: String(op.n || ''), location: op.location || (line && line.location) || '', type: op.door_type || (line && line.type) || '',
      dbl: dbl, per: per, jambW: +op.jamb_w > 0 ? +op.jamb_w : 0, swing: op.swing || '', match: !!op.hinge_match,
      openW: +op.open_w || 0, openH: +op.open_h || 0, doorW: dw, doorH: dh, each: each, qty: each * per,
      size: thick ? '3 1/2"' : '3" x 1/4" radius', missing: missing};
  }
  /* the three pieces per opening (Andrew): hinge side, strike side, header.
     A double has a hinge side on both legs and no strike. */
  function pieces(p){
    var leg = p.dbl ? ['Hinge Side Jamb (Left)', 'Hinge Side Jamb (Right)'] : ['Hinge Side Jamb', 'Strike Side Jamb'];
    return leg.concat(['Header Jamb']).map(function(name, i){
      return {key: 'jamb:' + p.n + ':' + ['a', 'b', 'h'][i], name: name,
        sub: p.jambW ? frac(p.jambW) + '" Wide' : 'Jamb Width Not On The Sheet'};
    });
  }
  /* front view, looking into the room, to true proportions of the rough opening */
  /* shims (Andrew 24 Dec): 4 a side for door heights 80 to 90, 5 a side for
     96; across the top 1 on a single, 3 on a double. Where each sits is not
     given: drawn evenly from the top hinge to the bottom hinge on each side,
     and centred (single) or at the quarters and middle (double) on the top. */
  function shimPlan(p){
    var side = !p.doorH ? 0 : p.doorH > 90 ? 5 : 4;
    return {side: side, top: p.dbl ? 3 : 1};
  }
  function insideW(p){
    if(!(p.doorW > 0)) return null;
    var slab = p.doorW * (p.dbl ? 2 : 1);
    return {max: slab + 0.25, min: slab - (p.dbl ? 2 : 1)};
  }
  function draw(p){
    var W = 360, top = 52, maxH = 360, real = p.openW > 0 && p.openH > 0;
    // no rough opening size on the sheet: a plain 36 x 82 shape, marked Not To Scale (nothing is worked out from it)
    var ow = real ? p.openW : (p.dbl ? 64 : 36), oh = real ? p.openH : 82;
    var k = Math.min((W - 150) / ow, maxH / oh), w = ow * k, h = oh * k, x0 = (W - w) / 2;
    var j = Math.max(6, 0.75 * k), g = Math.max(6, 0.5 * k), fr = Math.max(9, 1.5 * k);   // jamb, shim gap, framing (drawn sizes)
    var o = '<defs><marker id="ja" viewBox="0 0 10 10" refX="5" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M10 0 L0 5 L10 10 Z" fill="#C80000"/></marker></defs><style>.jl{fill:#E4D3B0;stroke:#17171A;stroke-width:1.4}.jr{fill:none;stroke:#9a9aa2;stroke-width:1.2;stroke-dasharray:5 4}' +
      '.jf{fill:#D9D9DE;stroke:#6E6E76;stroke-width:1.1}.jw{fill:#1E3A8A}' +
      '.jd{stroke:#C80000;stroke-width:1.2;fill:none}.jt{font:700 12px Segoe UI,Arial,sans-serif;fill:#17171A}.jx{font:700 12px Segoe UI,Arial,sans-serif;fill:#C80000}' +
      '.js{font:11px Segoe UI,Arial,sans-serif;fill:#6E6E76}.jb{font:700 11px Segoe UI,Arial,sans-serif;fill:#1E3A8A}.jh{fill:#C80000}</style>';
    o += '<text x="' + (W / 2) + '" y="16" text-anchor="middle" class="jt">FRONT VIEW \u00b7 LOOKING INTO THE ROOM</text>';
    // rough framing (Andrew 24 Dec): studs each side and the framed header, around the rough opening
    o += '<rect x="' + (x0 - fr) + '" y="' + (top - fr) + '" width="' + fr + '" height="' + (h + fr) + '" class="jf"/>';
    o += '<rect x="' + (x0 + w) + '" y="' + (top - fr) + '" width="' + fr + '" height="' + (h + fr) + '" class="jf"/>';
    o += '<rect x="' + x0 + '" y="' + (top - fr) + '" width="' + w + '" height="' + fr + '" class="jf"/>';
    o += '<text x="' + (W / 2) + '" y="' + (top - fr - 6) + '" text-anchor="middle" class="js">Rough Framing</text>';
    o += '<rect x="' + x0 + '" y="' + top + '" width="' + w + '" height="' + h + '" class="jr"/>';
    // the jamb, a shim gap inside the framing. The header sits ON TOP of the legs (Andrew 24 Dec).
    var jx = x0 + g, jw = w - 2 * g, jt = top + g, jh = h - g;
    o += '<rect x="' + jx + '" y="' + (jt + j) + '" width="' + j + '" height="' + (jh - j) + '" class="jl"/>';
    o += '<rect x="' + (jx + jw - j) + '" y="' + (jt + j) + '" width="' + j + '" height="' + (jh - j) + '" class="jl"/>';
    o += '<rect x="' + jx + '" y="' + jt + '" width="' + jw + '" height="' + j + '" class="jl"/>';
    o += '<text x="' + (W / 2) + '" y="' + (jt + j + 14) + '" text-anchor="middle" class="js">Header</text>';
    var left = p.swing ? p.swing[0] === 'L' : null, sides = p.dbl ? ['L', 'R'] : (left === null ? [] : [left ? 'L' : 'R']);
    // hinge tops: 7" from the top of the jamb, 11" up from the bottom, the rest evenly between (the sheet's rule)
    var legH = oh - 0.5, ys = [];
    if(p.each){ ys = [7]; var last = legH - 11; for(var i = 1; i < p.each - 1; i++) ys.push(7 + (last - 7) * i / (p.each - 1)); ys.push(last); }
    var hz = Math.max(8, 3.5 * k);
    // the hinge count is the take off sheet's (by door height and core): none known = said so, nothing drawn
    var cy = top + h * 0.3;
    if(!p.each) o += '<text x="' + (W / 2) + '" y="' + cy + '" text-anchor="middle" class="jx">Hinge Count</text><text x="' + (W / 2) + '" y="' + (cy + 15) + '" text-anchor="middle" class="jx">Needs Door Height</text>';
    else o += '<text x="' + (W / 2) + '" y="' + cy + '" text-anchor="middle" class="jt">' + p.each + ' Hinges' + (p.dbl ? ' Each Side' : '') + '</text>' +
      '<text x="' + (W / 2) + '" y="' + (cy + 15) + '" text-anchor="middle" class="js">' + esc(p.size) + '</text>';
    sides.forEach(function(sd){
      var hx = sd === 'L' ? jx + j - 3 : jx + jw - j - 3;
      ys.forEach(function(y){ o += '<rect x="' + hx + '" y="' + (jt + y * k) + '" width="6" height="' + hz + '" class="jh"/>'; });
    });
    // finished inside jamb width (Andrew 24 Dec): slab width + 1/4" is the most; down to 1" under a single, 2" under a double
    var fi = insideW(p), iy = top + h * 0.72;
    if(fi){
      o += '<line x1="' + (jx + j) + '" y1="' + iy + '" x2="' + (jx + jw - j) + '" y2="' + iy + '" class="jd" marker-start="url(#ja)" marker-end="url(#ja)"/>' +
        '<text x="' + (W / 2) + '" y="' + (iy - 6) + '" text-anchor="middle" class="jx">' + esc(frac(fi.max)) + '" Inside</text>' +
        '<text x="' + (W / 2) + '" y="' + (iy + 14) + '" text-anchor="middle" class="js">Min ' + esc(frac(fi.min)) + '"</text>';
    } else o += '<text x="' + (W / 2) + '" y="' + iy + '" text-anchor="middle" class="jx">Inside Width Needs The Door Size</text>';
    // the strike (Andrew 24 Dec): 36" up from the floor, on the strike side of a single
    if(!p.dbl && left !== null){
      var sx = left ? jx + jw - j - 3 : jx + j - 3, sy = top + h - 36 * k, shh = Math.max(9, 2.25 * k);
      o += '<rect x="' + sx + '" y="' + (sy - shh / 2) + '" width="6" height="' + shh + '" fill="#17171A"/>' +
        '<line x1="' + (left ? x0 + w + fr + 4 : x0 - fr - 4) + '" y1="' + sy + '" x2="' + (left ? x0 + w + fr + 4 : x0 - fr - 4) + '" y2="' + (top + h) + '" class="jd"/>' +
        '<text x="' + (left ? x0 + w + fr + 8 : x0 - fr - 8) + '" y="' + (sy + (top + h - sy) / 2 + 4) + '" text-anchor="' + (left ? 'start' : 'end') + '" class="jx">36"</text>';
    }
    // shims, in the gap between jamb and framing
    var sp = shimPlan(p), wedgeV = function(x, y, flip){ var a = flip ? -1 : 1; return '<polygon points="' + x + ',' + (y - 7) + ' ' + (x + a * g) + ',' + (y - 4) + ' ' + (x + a * g) + ',' + (y + 4) + ' ' + x + ',' + (y + 7) + '" class="jw"/>'; };
    if(sp.side){
      var s0 = 7 + 1.75, s1 = (ys.length ? ys[ys.length - 1] : legH - 11) + 1.75;
      for(var n = 0; n < sp.side; n++){
        var yy = jt + (s0 + (s1 - s0) * n / (sp.side - 1)) * k;
        o += wedgeV(x0, yy, false) + wedgeV(x0 + w, yy, true);
      }
    }
    for(var m = 0; m < sp.top; m++){
      var xx = sp.top === 1 ? x0 + w / 2 : x0 + w * (m + 1) / 4;
      o += '<polygon points="' + (xx - 7) + ',' + top + ' ' + (xx - 4) + ',' + (top + g) + ' ' + (xx + 4) + ',' + (top + g) + ' ' + (xx + 7) + ',' + top + '" class="jw"/>';
    }
    var lab = function(sd, txt){ var x = sd === 'L' ? x0 - fr - 6 : x0 + w + fr + 6; return '<text x="' + x + '" y="' + (top + h / 2) + '" text-anchor="' + (sd === 'L' ? 'end' : 'start') + '" class="jt">' + txt + '</text>'; };
    if(p.dbl){ o += lab('L', 'Hinge') + lab('R', 'Hinge'); }
    else if(left !== null){ o += lab(left ? 'L' : 'R', 'Hinge') + lab(left ? 'R' : 'L', 'Strike'); }
    else o += '<text x="' + (W / 2) + '" y="' + (top + h / 2) + '" text-anchor="middle" class="jx">Hinge Side Not On The Sheet</text>';
    if(p.swing) (SWING[p.swing] || p.swing).split(', ').forEach(function(t, n){ o += '<text x="' + (W / 2) + '" y="' + (top + h / 2 + 18 + n * 14) + '" text-anchor="middle" class="js">' + esc(t) + '</text>'; });
    // dimensions and the key
    var by = top + h + 22;
    if(real){
      o += '<line x1="' + x0 + '" y1="' + by + '" x2="' + (x0 + w) + '" y2="' + by + '" class="jd"/>' +
        '<text x="' + (W / 2) + '" y="' + (by + 16) + '" text-anchor="middle" class="jx">Rough Opening ' + esc(frac(p.openW)) + '" x ' + esc(frac(p.openH)) + '"</text>';
    } else o += '<text x="' + (W / 2) + '" y="' + (by + 6) + '" text-anchor="middle" class="jx">Rough Opening Size Not On The Sheet \u00b7 Not To Scale</text>';
    o += '<text x="' + (W / 2) + '" y="' + (by + 34) + '" text-anchor="middle" class="' + (p.jambW ? 'jt' : 'jx') + '">' + (p.jambW ? 'Jamb ' + esc(frac(p.jambW)) + '" Wide' : 'Jamb Width Not On The Sheet') + '</text>';
    o += '<polygon points="96,' + (by + 46) + ' 104,' + (by + 49) + ' 104,' + (by + 55) + ' 96,' + (by + 58) + '" class="jw"/>' +
      '<text x="110" y="' + (by + 56) + '" class="jb">' + (sp.side ? 'Shims: ' + sp.side + ' each side, ' : 'Side shims need the door height, ') + sp.top + ' across the top</text>';
    if(fi) o += '<text x="' + (W / 2) + '" y="' + (by + 92) + '" text-anchor="middle" class="js">Finished inside width ' + esc(frac(fi.max)) + '" most, ' + esc(frac(fi.min)) + '" least</text>';
    o += '<rect x="96" y="' + (by + 64) + '" width="6" height="10" class="jh"/><text x="110" y="' + (by + 73) + '" class="js">Hinges</text>' +
      (p.dbl ? '' : '<rect x="170" y="' + (by + 64) + '" width="6" height="10" fill="#17171A"/><text x="184" y="' + (by + 73) + '" class="js">Strike, 36" up from the floor</text>');
    return '<svg viewBox="0 0 ' + W + ' ' + (by + 100) + '" xmlns="http://www.w3.org/2000/svg">' + o + '</svg>';
  }
  /* Andrew 24 Dec: the top view with the door partly open, showing the swing,
     exactly as the jamb take off sheet draws it (measurement app swingPaths,
     44 x 60 box, looking into the room). */
  function swingPaths(k){
    var right = k[0] === 'R', out = k[1] === 'O', X = function(x){ return right ? 44 - x : x; };
    var pts = out ? [[12, 6], [3, 2], [3, 59], [12, 56]] : [[12.5, 6.5], [25, 11.5], [25, 51.5], [12.5, 55.5]];
    return {frame: 'M' + X(12) + ' 58 L' + X(12) + ' 5 L' + X(33) + ' 5 L' + X(33) + ' 58',
            door: 'M' + pts.map(function(p){ return X(p[0]) + ' ' + p[1]; }).join(' L') + ' Z', knob: out ? [X(5.5), 33] : [X(22.5), 32]};
  }
  function topView(p){
    if(!p.swing || !/^[LR][IO]$/.test(p.swing)) return '<svg viewBox="0 0 360 60" xmlns="http://www.w3.org/2000/svg"><text x="180" y="34" text-anchor="middle" fill="#C80000" style="font:700 13px Segoe UI,Arial,sans-serif">Swing Direction Not On The Sheet</text></svg>';
    var q = swingPaths(p.swing);
    return '<svg viewBox="0 0 360 200" xmlns="http://www.w3.org/2000/svg"><g transform="translate(116 8) scale(2.9)">' +
      '<path d="' + q.frame + '" fill="none" stroke="#17171A" stroke-width="2"/><path d="' + q.door + '" fill="#E4D3B0" stroke="#17171A" stroke-width="1.4"/>' +
      '<circle cx="' + q.knob[0] + '" cy="' + q.knob[1] + '" r="1.6" fill="#17171A"/></g>' +
      '<text x="180" y="196" text-anchor="middle" style="font:700 13px Segoe UI,Arial,sans-serif;fill:#17171A">' + esc(SWING[p.swing]) + (p.dbl ? ' (Active Door)' : '') + '</text></svg>';
  }
  /* the hinge placement detail, as the sheet prints it */
  function detail(){
    return '<svg viewBox="0 0 360 150" xmlns="http://www.w3.org/2000/svg" font-family="Segoe UI, Arial, sans-serif">' +
      '<rect x="14" y="10" width="22" height="130" fill="#E4D3B0" stroke="#17171A" stroke-width="1.2"/>' +
      [22, 65, 108].map(function(y){ return '<rect x="30" y="' + y + '" width="8" height="14" fill="#C80000"/>'; }).join('') +   // middle evenly between (Andrew 24 Dec)
      '<line x1="52" y1="10" x2="52" y2="22" stroke="#17171A"/><text x="60" y="20" font-size="11" fill="#17171A">7" top of jamb to top of the top hinge</text>' +
      '<line x1="52" y1="108" x2="52" y2="140" stroke="#17171A"/><text x="60" y="128" font-size="11" fill="#17171A">11" bottom of jamb to top of the bottom hinge</text>' +
      '<text x="60" y="74" font-size="11" fill="#17171A">Any others evenly spaced between</text>' +
      '<text x="60" y="90" font-size="11" fill="#6E6E76">Backset 1/4" on all GIDC machined jambs</text></svg>';
  }
  /* first draft steps, marked for Andrew */
  function steps(p){
    var s = [];
    if(p.missing.length) s.push('Missing from the jamb sheet: ' + p.missing.join(', ') + '. Check with the office before cutting or installing.');
    if(p.match) s.push(HINGE_NOTE + '.');
    s.push('Check the rough opening for plumb, level and square, and the floor for level.');
    var sp = shimPlan(p);
    s.push(p.dbl ? 'Set both hinge side jambs, then the header.' : 'Set the hinge side jamb first, plumb both ways, then the header, then the strike side.');
    s.push(sp.side ? 'Shim between the jamb and the framing: ' + sp.side + ' shims on each side and ' + sp.top + ' across the top.' : 'Shims: ' + sp.top + ' across the top; the side count needs the door height (4 a side for 80 to 90, 5 for 96).');
    var fw = insideW(p);
    if(fw) s.push('Finished inside width ' + frac(fw.max) + '" (slab plus 1/4"). It can go down to ' + frac(fw.min) + '", never wider.');
    if(!p.dbl) s.push('Strike 36" up from the floor, on the strike side.');
    s.push('Keep the jamb faces flush with the wall on both sides.');
    s.push('Check the opening is square and the same width at the top, middle and bottom.');
    return s;
  }
  root.GidcJambs = {insideW: insideW, shimPlan: shimPlan, plan: plan, pieces: pieces, draw: draw, topView: topView, detail: detail, steps: steps, frac: frac, SWING: SWING, HINGE_NOTE: HINGE_NOTE};
})(window);
