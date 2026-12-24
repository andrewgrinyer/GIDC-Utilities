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
    // the sales contract (Quotation Utility signed line) first, Andrew 24 Dec; Access only when the contract has none
    var c = op.contract || {}, cW = +c.slab_w > 0 ? +c.slab_w : 0, cH = +c.slab_h > 0 ? +c.slab_h : (+c.height > 0 ? +c.height : 0);
    var aW = line && +line.order_w > 0 ? +line.order_w : 0, aH = line && +line.order_h > 0 ? +line.order_h : 0;
    var dh = cH || aH || (+op.height > 0 ? +op.height : 0);
    var dw = cW || aW || (+op.width > 0 ? +op.width : 0);
    var diff = (cW && aW && Math.abs(cW - aW) > 0.01) || (cH && aH && Math.abs(cH - aH) > 0.01) ?
      frac(cW || aW) + '" x ' + frac(cH || aH) + '" and Access says ' + frac(aW || cW) + '" x ' + frac(aH || cH) + '"' : '';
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
      size: thick ? '3 1/2"' : '3" x 1/4" radius', missing: missing,
      cW: cW, cH: cH, style: c.style || '', diff: diff, contractMissing: !cW || !cH, hingeL: thick ? 3.5 : 3};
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
     (Andrew 24 Dec): top and bottom shims at the very top and bottom of each leg, the rest evenly between,
     and centred (single) or at the quarters and middle (double) on the top. */
  function shimPlan(p){
    var side = !p.doorH ? 0 : p.doorH > 90 ? 5 : 4;
    return {side: side, top: p.dbl ? 3 : 1};
  }
  /* shaker stile and rail doors (Andrew 24 Dec): the inside width may only go 5/8" under a single, 1 1/4" under a double.
     Shaker = the contract style says shaker. No style on the contract = the tighter shaker minimum, flagged. */
  // SHAKER_STYLES: the contract style names Andrew confirms are shaker stile and rail (24 Dec: asked). Until a style is
  // known either way it gets the tighter shaker least, flagged. A name with "shaker" in it counts.
  // Andrew 24 Dec: of the contract styles, 1 Lite Mirror and 1 Lite Laminated are shaker stile and rail;
  // Whitman, Alki, Bonneville, Mercer, Rosario and every Glissade style are not.
  var SHAKER_STYLES = ['1 lite mirror', '1 lite laminated'], NOT_SHAKER = ['whitman', 'alki', 'bonneville', 'mercer', 'rosario'];
  function shaker(p){
    var st = String(p.style || '').trim().toLowerCase().replace(/\s+/g, ' ');
    if(!st) return null;
    if(/shaker/.test(st) || SHAKER_STYLES.indexOf(st) >= 0) return true;
    return NOT_SHAKER.indexOf(st) >= 0 || /^glissade\b/.test(st) ? false : null;
  }
  /* finished inside sizes (Andrew 24 Dec), from the SALES CONTRACT door size only:
     width = slab + 1/4" most; least 1" under a single, 2" under a double (shaker 5/8", 1 1/4").
     height = door height + 1/2", never more; no least given. */
  function insideW(p){
    if(!(p.cW > 0)) return null;
    var slab = p.cW * (p.dbl ? 2 : 1), sh = shaker(p), tight = sh !== false;
    return {max: slab + 0.25, min: slab - (p.dbl ? (tight ? 1.25 : 2) : (tight ? 0.625 : 1)), shaker: sh};
  }
  function insideH(p){ return p.cH > 0 ? p.cH + 0.5 : 0; }
  /* hinge tops from the top of the jamb opening (underside of the header): 7" down for the top one, the bottom one 11" up
     from the floor, the rest evenly between, X apart (top of hinge to top of hinge) */
  function hingeYs(p){
    var ih = insideH(p) || (p.doorH > 0 ? p.doorH + 0.5 : 0);
    if(!p.each || !ih) return null;
    // even spacing (Andrew 24 Dec): X is the clear space from the bottom of one hinge to the top of the next, all equal
    var L = p.hingeL || 3, last = ih - 11, step = (last - 7) / (p.each - 1), ys = [];
    for(var i = 0; i < p.each; i++) ys.push(i === p.each - 1 ? last : 7 + step * i);
    return {ih: ih, ys: ys, L: L, gap: step - L, x: p.each > 2 ? step - L : 0};
  }
  function shimPlan(p){
    var side = !p.doorH ? 0 : p.doorH > 90 ? 5 : 4;
    return {side: side, top: p.dbl ? 3 : 1};
  }
  function draw(p){
    var W = 380, top = roughCheck(p).length ? 82 : 64, maxH = 360, real = p.openW > 0 && p.openH > 0;
    // no rough opening size on the sheet: a plain 36 x 82 shape, marked Not To Scale (nothing is worked out from it)
    var ow = real ? p.openW : (p.dbl ? 64 : 36), oh = real ? p.openH : 82;
    var k = Math.min((W - 180) / ow, maxH / oh), w = ow * k, h = oh * k, x0 = (W - w) / 2;
    var j = Math.max(6, 0.75 * k), g = Math.max(6, 0.5 * k), fr = Math.max(9, 1.5 * k);   // jamb, shim gap, framing (drawn sizes)
    var o = '<defs><marker id="ja" viewBox="0 0 10 10" refX="10" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0 0 L10 5 L0 10 Z" fill="#C80000"/></marker>' +
      '<marker id="jk" viewBox="0 0 10 10" refX="10" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0 0 L10 5 L0 10 Z" fill="#17171A"/></marker></defs>' +
      '<style>.jl{fill:#E4D3B0;stroke:#17171A;stroke-width:1.4}.jr{fill:none;stroke:#9a9aa2;stroke-width:1.2;stroke-dasharray:5 4}' +
      '.jf{fill:#D9D9DE;stroke:#6E6E76;stroke-width:1.1}.jw{fill:#1E3A8A}.je{stroke:#C80000;stroke-width:.8;stroke-dasharray:2 2}' +
      '.jd{stroke:#C80000;stroke-width:1.2;fill:none}.jt{font:700 12px Segoe UI,Arial,sans-serif;fill:#17171A}.jx{font:700 12px Segoe UI,Arial,sans-serif;fill:#C80000}' +
      '.js{font:11px Segoe UI,Arial,sans-serif;fill:#6E6E76}.jb{font:700 11px Segoe UI,Arial,sans-serif;fill:#1E3A8A}.jh{fill:#C80000}</style>';
    var dim = function(x1, y1, x2, y2){ return '<line x1="' + x1 + '" y1="' + y1 + '" x2="' + x2 + '" y2="' + y2 + '" class="jd" marker-start="url(#ja)" marker-end="url(#ja)"/>'; };
    var ext = function(x1, y1, x2, y2){ return '<line x1="' + x1 + '" y1="' + y1 + '" x2="' + x2 + '" y2="' + y2 + '" class="je"/>'; };
    var txt = function(x, y, t, cls, anc){ return '<text x="' + x + '" y="' + y + '" text-anchor="' + (anc || 'middle') + '" class="' + cls + '">' + esc(t) + '</text>'; };
    o += txt(W / 2, 16, 'FRONT VIEW \u00b7 LOOKING INTO THE ROOM', 'jt');
    if(roughCheck(p).length) o += txt(W / 2, 34, 'DOOR TOO BIG FOR THE ROUGH OPENING', 'jx');
    // rough framing (Andrew 24 Dec): studs each side and the framed header, around the rough opening
    o += '<rect x="' + (x0 - fr) + '" y="' + (top - fr) + '" width="' + fr + '" height="' + (h + fr) + '" class="jf"/>';
    o += '<rect x="' + (x0 + w) + '" y="' + (top - fr) + '" width="' + fr + '" height="' + (h + fr) + '" class="jf"/>';
    o += '<rect x="' + x0 + '" y="' + (top - fr) + '" width="' + w + '" height="' + fr + '" class="jf"/>';
    o += txt(W / 2, top - fr - 6, 'Rough Framing', 'js');
    o += '<rect x="' + x0 + '" y="' + top + '" width="' + w + '" height="' + h + '" class="jr"/>';
    // the jamb, a shim gap inside the framing. The header sits ON TOP of the legs (Andrew 24 Dec).
    var jx = x0 + g, jw = w - 2 * g, jt = top + g, jh = h - g, iTop = jt + j, floor = top + h;
    o += '<rect x="' + jx + '" y="' + iTop + '" width="' + j + '" height="' + (jh - j) + '" class="jl"/>';
    o += '<rect x="' + (jx + jw - j) + '" y="' + iTop + '" width="' + j + '" height="' + (jh - j) + '" class="jl"/>';
    o += '<rect x="' + jx + '" y="' + jt + '" width="' + jw + '" height="' + j + '" class="jl"/>';
    o += txt(W / 2, iTop + 14, 'Header', 'js');
    var left = p.swing ? p.swing[0] === 'L' : null, sides = p.dbl ? ['L', 'R'] : (left === null ? [] : [left ? 'L' : 'R']);
    if(p.dbl){ o += txt(jx, top - fr - 20, 'Hinge Side', 'jt') + txt(jx + jw, top - fr - 20, 'Hinge Side', 'jt'); }
    else if(left !== null){ o += txt(left ? jx : jx + jw, top - fr - 20, 'Hinge Side', 'jt') + txt(left ? jx + jw : jx, top - fr - 20, 'Strike Side', 'jt'); }
    else o += txt(W / 2, top + h / 2, 'Hinge Side Not On The Sheet', 'jx');
    // inches from the underside of the header (Y) to the drawing
    var hy = hingeYs(p), ih = hy ? hy.ih : (oh - 1.5), Y = function(inch){ return iTop + inch / ih * (floor - iTop); };
    if(hy) sides.forEach(function(sd){
      var hx = sd === 'L' ? jx + j - 3 : jx + jw - j - 3;
      hy.ys.forEach(function(y){ o += '<rect x="' + hx + '" y="' + Y(y) + '" width="6" height="' + (Y(y + hy.L) - Y(y)) + '" class="jh"/>'; });
    });
    // centre text sits between the inside height line (hinge side) and the far leg
    var hs0 = p.dbl || left === null ? 'L' : (left ? 'L' : 'R'), ihx0 = hs0 === 'L' ? jx + j + 16 : jx + jw - j - 16;
    var cx = hs0 === 'L' ? (ihx0 + 14 + jx + jw - j) / 2 : (jx + j + ihx0 - 14) / 2, cy = top + h * 0.3;
    if(!p.each) o += txt(cx, cy, 'Hinge Count', 'jx') + txt(cx, cy + 15, 'Needs Door Height', 'jx');
    else o += txt(cx, cy, p.each + ' Hinges' + (p.dbl ? ' Each Side' : ''), 'jt') + txt(cx, cy + 15, p.size, 'js');
    if(p.swing) (SWING[p.swing] || p.swing).split(', ').forEach(function(t, n){ o += txt(cx, top + h / 2 + 4 + n * 14, t, 'js'); });
    // hinge dimensions (Andrew 24 Dec): 7" top, 11" bottom, X between that should match, on the hinge side
    var hs = p.dbl || left === null ? 'L' : (left ? 'L' : 'R'), dx = hs === 'L' ? x0 - fr - 14 : x0 + w + fr + 14, ta = hs === 'L' ? 'end' : 'start', tx = hs === 'L' ? dx - 5 : dx + 5;
    var lx = hs === 'L' ? jx + j : jx + jw - j;
    if(hy && sides.length){
      // 7" top of jamb to top of top hinge; X bottom of a hinge to top of the next; 11" floor to top of the bottom hinge
      var segs = [[0, hy.ys[0], '7"']], ins = insideH(p);
      for(var q = 0; q < hy.ys.length - 1; q++){
        var g1 = hy.ys[q] + hy.L, g2 = hy.ys[q + 1];
        segs.push([g1, g2, hy.x ? 'X' + (ins ? ' ' + frac(Math.round(hy.gap * 16) / 16) + '"' : '') : (ins ? frac(Math.round(hy.gap * 16) / 16) + '"' : '')]);
      }
      segs.push([hy.ys[hy.ys.length - 1], ih, '11"']);
      var seen = {};
      segs.forEach(function(sg){
        [sg[0], sg[1]].forEach(function(v){ if(!seen[v]){ seen[v] = 1; o += ext(lx, Y(v), dx + (hs === 'L' ? -4 : 4), Y(v)); } });
        var a1 = Y(sg[0]), a2 = Y(sg[1]);
        o += dim(dx, a1, dx, a2) + txt(tx, (a1 + a2) / 2 + 4, sg[2], 'jx', ta);
      });
    }
    // the strike / latch (Andrew 24 Dec): 36" up from the floor, a leader to it, dimensioned from the floor
    if(!p.dbl && left !== null){
      var sx = left ? jx + jw - j - 3 : jx + j - 3, sy = floor - 36 / ih * (floor - iTop), shh = Math.max(9, 2.25 * k);
      var sdx = left ? x0 + w + fr + 14 : x0 - fr - 14;
      o += '<rect x="' + sx + '" y="' + (sy - shh / 2) + '" width="6" height="' + shh + '" fill="#17171A"/>' +
        ext(sx + 3, sy, sdx + (left ? 4 : -4), sy) + ext(jx + (left ? jw : 0), floor, sdx + (left ? 4 : -4), floor) +
        dim(sdx, sy, sdx, floor) + txt(left ? sdx + 5 : sdx - 5, (sy + floor) / 2 + 4, '36"', 'jx', left ? 'start' : 'end');
      // leader from outside the framing, on the strike side
      var lx2 = left ? x0 + w + fr + 4 : x0 - fr - 4, ly2 = sy - 46;
      o += '<line x1="' + (left ? lx2 + 6 : lx2 - 6) + '" y1="' + (ly2 + 5) + '" x2="' + (left ? sx + 8 : sx - 2) + '" y2="' + (sy - 4) + '" stroke="#17171A" stroke-width="1.1" marker-end="url(#jk)"/>' +
        txt(lx2, ly2, 'Latch / Strike', 'jt', left ? 'start' : 'end');
    }
    // finished inside width and height (Andrew 24 Dec), from the sales contract
    var fi = insideW(p), iy = top + h * 0.7;
    if(fi){
      o += dim(jx + j, iy, jx + jw - j, iy) + txt(cx, iy - 6, frac(fi.max) + '" Max', 'jx') + txt(cx, iy + 15, 'Min ' + frac(fi.min) + '"', 'js');
    } else o += txt(W / 2, iy, 'Inside Width: No Door Size', 'jx') + txt(W / 2, iy + 15, 'On The Sales Contract', 'jx');
    // inside height: just inside the hinge side leg, label running up the line
    var fh = insideH(p), ihx = hs === 'L' ? jx + j + 16 : jx + jw - j - 16;
    if(fh){
      var my = (iTop + floor) / 2, lx3 = ihx + (hs === 'L' ? 13 : -5);
      o += dim(ihx, iTop, ihx, floor) + '<text transform="translate(' + lx3 + ' ' + my + ') rotate(-90)" text-anchor="middle" class="jx">' + esc(frac(fh) + '" Max') + '</text>';
    } else o += txt(W / 2, top + h * 0.86, 'Inside Height: No Door Size', 'jx');
    // shims, in the gap between jamb and framing
    var sp = shimPlan(p), wedgeV = function(x, y, flip){ var a = flip ? -1 : 1; return '<polygon points="' + x + ',' + (y - 7) + ' ' + (x + a * g) + ',' + (y - 4) + ' ' + (x + a * g) + ',' + (y + 4) + ' ' + x + ',' + (y + 7) + '" class="jw"/>'; };
    if(sp.side){
      // Andrew 24 Dec: the top shim at the very top of the leg, the bottom one at the very bottom, the rest evenly between
      var s0 = iTop + 7, s1 = floor - 7;
      for(var n = 0; n < sp.side; n++){
        var yy = s0 + (s1 - s0) * n / (sp.side - 1);
        o += wedgeV(x0, yy, false) + wedgeV(x0 + w, yy, true);
      }
    }
    for(var m = 0; m < sp.top; m++){
      var xx = sp.top === 1 ? x0 + w / 2 : x0 + w * (m + 1) / 4;
      o += '<polygon points="' + (xx - 7) + ',' + top + ' ' + (xx - 4) + ',' + (top + g) + ' ' + (xx + 4) + ',' + (top + g) + ' ' + (xx + 7) + ',' + top + '" class="jw"/>';
    }
    // rough opening dimension, with extension lines and arrows
    var by = floor + 22;
    if(real){
      o += ext(x0, floor + 2, x0, by + 4) + ext(x0 + w, floor + 2, x0 + w, by + 4) + dim(x0, by, x0 + w, by) +
        txt(W / 2, by + 16, 'Rough Opening ' + frac(p.openW) + '" x ' + frac(p.openH) + '"', 'jx');
    } else o += txt(W / 2, by + 6, 'Rough Opening Size Not On The Sheet \u00b7 Not To Scale', 'jx');
    o += txt(W / 2, by + 34, p.jambW ? 'Jamb Depth ' + frac(p.jambW) + '"' : 'Jamb Depth Not On The Sheet', p.jambW ? 'jt' : 'jx');
    o += '<polygon points="96,' + (by + 46) + ' 104,' + (by + 49) + ' 104,' + (by + 55) + ' 96,' + (by + 58) + '" class="jw"/>' +
      txt(110, by + 56, (sp.side ? 'Shims: ' + sp.side + ' each side, ' : 'Side shims need the door height, ') + sp.top + ' across the top', 'jb', 'start');
    o += '<rect x="96" y="' + (by + 64) + '" width="6" height="10" class="jh"/>' + txt(110, by + 73, 'Hinges', 'js', 'start') +
      (p.dbl ? '' : '<rect x="170" y="' + (by + 64) + '" width="6" height="10" fill="#17171A"/>' + txt(184, by + 73, 'Latch / Strike', 'js', 'start'));
    return '<svg viewBox="0 0 ' + W + ' ' + (by + 84) + '" xmlns="http://www.w3.org/2000/svg">' + o + '</svg>';
  }
  /* the notes under the drawing (Andrew 24 Dec), plain text so they wrap on a phone */
  /* Andrew 24 Dec: the door on the contract must be at least 1 1/2" narrower and 1 1/2" shorter than the
     measured rough opening (measurement app). Returns the problems, empty when it fits or can't be judged. */
  function roughCheck(p){
    var out = [];
    if(!(p.openW > 0 && p.openH > 0 && p.cW > 0 && p.cH > 0)) return out;
    var dw = p.cW * (p.dbl ? 2 : 1);
    if(p.openW - dw < 1.5 - 0.001) out.push('the door' + (p.dbl ? 's are ' : ' is ') + frac(dw) + '" wide, only ' + frac(Math.round((p.openW - dw) * 16) / 16) + '" under the ' + frac(p.openW) + '" rough opening (1 1/2" needed)');
    if(p.openH - p.cH < 1.5 - 0.001) out.push('the door is ' + frac(p.cH) + '" high, only ' + frac(Math.round((p.openH - p.cH) * 16) / 16) + '" under the ' + frac(p.openH) + '" rough opening (1 1/2" needed)');
    return out;
  }
  /* Andrew 24 Dec: rough opening much bigger than the door. Over 3" = blocking at the shim locations;
     4" or more = recommend a bigger door. Width compares all the doors of the opening. */
  function gapCheck(p){
    var out = {block: [], upsize: []};
    if(!(p.openW > 0 && p.openH > 0 && p.cW > 0 && p.cH > 0)) return out;
    var gw = p.openW - p.cW * (p.dbl ? 2 : 1), gh = p.openH - p.cH, r = function(v){ return frac(Math.round(v * 16) / 16); };
    [['width', gw], ['height', gh]].forEach(function(d){
      if(d[1] >= 4 - 0.001) out.upsize.push(d[0] + ' ' + r(d[1]) + '"');
      else if(d[1] > 3 + 0.001) out.block.push(d[0] + ' ' + r(d[1]) + '"');
    });
    return out;
  }
  function notes(p){
    var n = [], fi = insideW(p), fh = insideH(p), rc = roughCheck(p), gc = gapCheck(p);
    if(gc.upsize.length) n.push({red: true, t: 'Rough Opening Is 4" Or More Bigger Than The Door (' + gc.upsize.join(', ') + '). A Bigger Door Is Recommended. Contact The Project Manager, Nick Matsias. If It Is Built As Is, Add Blocking At The Shim Locations.'});
    if(gc.block.length) n.push({red: true, t: 'Rough Opening Is More Than 3" Bigger Than The Door (' + gc.block.join(', ') + '). Add Blocking At The Shim Locations.'});
    if(rc.length) n.push({red: true, t: 'Door Too Big For The Rough Opening: ' + rc.join('; ') + '. Do Not Build. Contact The Project Manager, Nick Matsias.'});
    if(p.contractMissing) n.push({red: true, t: 'The sales contract has no door size for this opening. Inside sizes are not shown. Check with the office.'});
    if(p.diff) n.push({red: true, t: 'The sales contract says ' + p.diff + '. The contract size is used here. Check with the office.'});
    if(fi){
      n.push({t: 'Inside Width: ' + frac(fi.max) + '" Max, ' + frac(fi.min) + '" Min. Please Make As Close To ' + frac(fi.max) + '" As Possible.'});
      if(fi.shaker === null) n.push({red: true, t: (p.style ? 'Not yet known if ' + p.style + ' is a shaker stile and rail door' : 'Door style not on the sales contract') + ', so the shaker min (' + (p.dbl ? '1 1/4' : '5/8') + '" under) is used.'});
      else if(fi.shaker) n.push({t: 'Shaker Stile And Rail Door: The Inside Width Can Only Go ' + (p.dbl ? '1 1/4' : '5/8') + '" Under The Door.'});
      n.push({t: 'If The Width Can\u2019t Work Within These Dimensions, Contact The Project Manager, Nick Matsias.'});
    }
    if(fh) n.push({t: 'Inside Height: ' + frac(fh) + '" Max, Floor To Underside Of The Header. Please Make As Close To ' + frac(fh) + '" As Possible. DO NOT EXCEED.'});
    if(p.jambW) n.push({t: 'Jamb Depth = Wall Thickness Plus 1/8". This ' + frac(p.jambW) + '" Jamb Suits A ' + frac(p.jambW - 0.125) + '" Wall. Confirm On Site Before Building.'});
    var hy = hingeYs(p);
    if(hy && hy.x) n.push({t: 'Hinges: 7" From The Top Of The Jamb To The Top Of The Top Hinge, 11" From The Floor To The Top Of The Bottom Hinge. X Is From The Bottom Of One Hinge To The Top Of The Next; Every X Should Match' + (insideH(p) ? ' (' + frac(Math.round(hy.gap * 16) / 16) + '")' : '') + '.'});
    return n;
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
    var rc = roughCheck(p);
    if(rc.length) s.push('STOP: ' + rc.join('; ') + '. Contact the project manager, Nick Matsias, before building.');
    var gc = gapCheck(p);
    if(gc.upsize.length) s.push('The rough opening is 4" or more bigger than the door (' + gc.upsize.join(', ') + '): a bigger door is recommended. Contact Nick Matsias before building.');
    if(gc.block.length || gc.upsize.length) s.push('Add blocking at the shim locations before shimming (gap over 3").');
    if(p.missing.length) s.push('Missing from the jamb sheet: ' + p.missing.join(', ') + '. Check with the office before cutting or installing.');
    if(p.match) s.push(HINGE_NOTE + '.');
    if(p.jambW) s.push('Confirm the wall thickness first: jamb depth is the wall plus 1/8" (this ' + frac(p.jambW) + '" jamb suits a ' + frac(p.jambW - 0.125) + '" wall).');
    else s.push('Confirm the wall thickness first: jamb depth is the wall plus 1/8".');
    s.push('Check the rough opening for plumb, level and square, and the floor for level.');
    var sp = shimPlan(p);
    s.push(p.dbl ? 'Set both hinge side jambs, then the header.' : 'Set the hinge side jamb first, plumb both ways, then the header, then the strike side.');
    s.push(sp.side ? 'Shim between the jamb and the framing: ' + sp.side + ' shims on each side (one at the very top, one at the very bottom, the rest evenly between) and ' + sp.top + ' across the top.' : 'Shims: ' + sp.top + ' across the top; the side count needs the door height (4 a side for 80 to 90, 5 for 96).');
    var fw = insideW(p);
    if(fw) s.push('Finished inside width ' + frac(fw.max) + '" (slab plus 1/4"), as close to it as possible. It can go down to ' + frac(fw.min) + '", never wider.');
    var fh = insideH(p);
    if(fh) s.push('Finished inside height ' + frac(fh) + '" from the floor to the underside of the header, as close as possible. Do not exceed.');
    s.push('Hinges: 7" down from the top of the jamb, 11" up from the floor, the rest evenly between. X is from the bottom of one hinge to the top of the next; check every X matches.');
    if(!p.dbl) s.push('Latch / strike 36" up from the floor, on the strike side.');
    s.push('Keep the jamb faces flush with the wall on both sides.');
    s.push('Check the opening is square and the same width at the top, middle and bottom.');
    return s;
  }
  root.GidcJambs = {gapCheck: gapCheck, roughCheck: roughCheck, notes: notes, insideH: insideH, hingeYs: hingeYs, shaker: shaker, insideW: insideW, shimPlan: shimPlan, plan: plan, pieces: pieces, draw: draw, topView: topView, detail: detail, steps: steps, frac: frac, SWING: SWING, HINGE_NOTE: HINGE_NOTE};
})(window);
