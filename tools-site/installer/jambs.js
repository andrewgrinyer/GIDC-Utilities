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
  function draw(p){
    var W = 360, top = 40, maxH = 380, real = p.openW > 0 && p.openH > 0;
    // no rough opening size on the sheet: a plain 36 x 82 shape, marked Not To Scale (nothing is worked out from it)
    var ow = real ? p.openW : (p.dbl ? 64 : 36), oh = real ? p.openH : 82;
    var k = Math.min((W - 120) / ow, maxH / oh), w = ow * k, h = oh * k, x0 = (W - w) / 2, j = Math.max(6, 0.75 * k);
    var o = '<style>.jl{fill:#E4D3B0;stroke:#17171A;stroke-width:1.4}.jr{fill:none;stroke:#9a9aa2;stroke-width:1.2;stroke-dasharray:5 4}' +
      '.jd{stroke:#C80000;stroke-width:1.2;fill:none}.jt{font:700 12px Segoe UI,Arial,sans-serif;fill:#17171A}.jx{font:700 12px Segoe UI,Arial,sans-serif;fill:#C80000}' +
      '.js{font:11px Segoe UI,Arial,sans-serif;fill:#6E6E76}.jh{fill:#C80000}</style>';
    o += '<text x="' + (W / 2) + '" y="16" text-anchor="middle" class="jt">FRONT VIEW \u00b7 LOOKING INTO THE ROOM</text>';
    o += '<rect x="' + x0 + '" y="' + top + '" width="' + w + '" height="' + h + '" class="jr"/>';
    // jamb legs and header, inside the rough opening
    // Andrew 24 Dec: the header sits ON TOP of the legs (full width), the legs stand under it
    o += '<rect x="' + x0 + '" y="' + (top + j) + '" width="' + j + '" height="' + (h - j) + '" class="jl"/>';
    o += '<rect x="' + (x0 + w - j) + '" y="' + (top + j) + '" width="' + j + '" height="' + (h - j) + '" class="jl"/>';
    o += '<rect x="' + x0 + '" y="' + top + '" width="' + w + '" height="' + j + '" class="jl"/>';
    o += '<text x="' + (W / 2) + '" y="' + (top + j + 14) + '" text-anchor="middle" class="js">Header</text>';
    var left = p.swing ? p.swing[0] === 'L' : null, sides = p.dbl ? ['L', 'R'] : (left === null ? [] : [left ? 'L' : 'R']);
    // hinge marks: 7" from the top, 11" up from the bottom, the rest evenly (on the leg, true scale)
    if(p.each){
      var ys = [7], last = oh - 11;
      for(var i = 1; i < p.each - 1; i++) ys.push(7 + (last - 7) * i / (p.each - 1));
      ys.push(last);
      sides.forEach(function(sd){
        var hx = sd === 'L' ? x0 + j - 3 : x0 + w - j - 3;
        ys.forEach(function(y){ o += '<rect x="' + hx + '" y="' + (top + y * k) + '" width="6" height="' + Math.max(8, 3.5 * k) + '" class="jh"/>'; });
      });
    }
    var lab = function(sd, txt){ var x = sd === 'L' ? x0 - 8 : x0 + w + 8; return '<text x="' + x + '" y="' + (top + h / 2) + '" text-anchor="' + (sd === 'L' ? 'end' : 'start') + '" class="jt">' + txt + '</text>'; };
    if(p.dbl){ o += lab('L', 'Hinge') + lab('R', 'Hinge'); }
    else if(left !== null){ o += lab(left ? 'L' : 'R', 'Hinge') + lab(left ? 'R' : 'L', 'Strike'); }
    else o += '<text x="' + (W / 2) + '" y="' + (top + h / 2) + '" text-anchor="middle" class="jx">Hinge Side Not On The Sheet</text>';
    if(p.swing) o += '<text x="' + (W / 2) + '" y="' + (top + h / 2 + 18) + '" text-anchor="middle" class="js">' + esc(SWING[p.swing] || p.swing) + '</text>';
    // dimensions: rough opening
    var by = top + h + 22;
    if(p.openW && p.openH){
      o += '<line x1="' + x0 + '" y1="' + by + '" x2="' + (x0 + w) + '" y2="' + by + '" class="jd"/>' +
        '<text x="' + (W / 2) + '" y="' + (by + 16) + '" text-anchor="middle" class="jx">Rough Opening ' + esc(frac(p.openW)) + '" x ' + esc(frac(p.openH)) + '"</text>';
    } else o += '<text x="' + (W / 2) + '" y="' + (by + 6) + '" text-anchor="middle" class="jx">Rough Opening Size Not On The Sheet \u00b7 Not To Scale</text>';
    o += '<text x="' + (W / 2) + '" y="' + (by + 34) + '" text-anchor="middle" class="jt">' + (p.jambW ? 'Jamb ' + esc(frac(p.jambW)) + '" Wide' : '') + '</text>';
    if(!p.jambW) o += '<text x="' + (W / 2) + '" y="' + (by + 34) + '" text-anchor="middle" class="jx">Jamb Width Not On The Sheet</text>';
    return '<svg viewBox="0 0 ' + W + ' ' + (by + 46) + '" xmlns="http://www.w3.org/2000/svg">' + o + '</svg>';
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
      [22, 72, 108].map(function(y){ return '<rect x="30" y="' + y + '" width="8" height="14" fill="#C80000"/>'; }).join('') +
      '<line x1="52" y1="10" x2="52" y2="22" stroke="#17171A"/><text x="60" y="20" font-size="11" fill="#17171A">7" top of jamb to top of the top hinge</text>' +
      '<line x1="52" y1="108" x2="52" y2="140" stroke="#17171A"/><text x="60" y="128" font-size="11" fill="#17171A">11" bottom of jamb to top of the bottom hinge</text>' +
      '<text x="60" y="80" font-size="11" fill="#17171A">Any others evenly spaced between</text>' +
      '<text x="60" y="96" font-size="11" fill="#6E6E76">Backset 1/4" on all GIDC machined jambs</text></svg>';
  }
  /* first draft steps, marked for Andrew */
  function steps(p){
    var s = [];
    if(p.missing.length) s.push('Missing from the jamb sheet: ' + p.missing.join(', ') + '. Check with the office before cutting or installing.');
    if(p.match) s.push(HINGE_NOTE + '.');
    s.push('Check the rough opening for plumb, level and square, and the floor for level.');
    s.push(p.dbl ? 'Set both hinge side jambs, then the header.' : 'Set the hinge side jamb first, plumb both ways and shimmed behind every hinge, then the header, then the strike side.');
    s.push('Keep the jamb faces flush with the wall on both sides.');
    s.push('Check the opening is square and the same width at the top, middle and bottom.');
    return s;
  }
  root.GidcJambs = {plan: plan, pieces: pieces, draw: draw, topView: topView, detail: detail, steps: steps, frac: frac, SWING: SWING, HINGE_NOTE: HINGE_NOTE};
})(window);
