/* Order Details: every drawing of a door (Andrew 24 Dec 2026: "We need
   buttons added to the orders app so we can open/review all associated
   drawings for each door. Jamb if applicable, manufacturing drawings, and
   install drawing.").

   Look only. Each door row has:
     Manufacturing  the Cutting drawing (orders/drawing.js, as before)
     Install        the Installer App's layout for that door type
                    (installer/layouts.js, GidcLayouts.draw), with its steps
     Jamb           only when the door's opening is on the Quotation
                    Utility jamb sheet as a Rough Opening: the Installer
                    App's jamb drawing (installer/jambs.js, GidcJambs),
                    read by order_jamb_sheet (sql/order-page.sql 7f)
   The jamb page here copies the Installer App's screenJamb fields; a
   change there should be made here too. */
(function(root){
  'use strict';
  var LAYOUT_TYPES = [1, 2, 3, 4, 7, 8, 11];
  function esc(s){ return String(s == null ? '' : s).replace(/[&<>"']/g, function(c){ return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]; }); }
  function same(a, b){ return String(a == null ? '' : a).trim() === String(b == null ? '' : b).trim(); }
  function install(l){
    if(!root.GidcLayouts || LAYOUT_TYPES.indexOf(l.type_id) < 0 || l.gdl) return null;
    var lay = root.GidcLayouts.draw(l);
    return lay && lay.svg ? lay : null;
  }
  function jambOp(sheet, l){ return (sheet || []).filter(function(op){ return same(op.n, l.opening); })[0] || null; }
  function fields(pairs){
    return '<table class="dd-f">' + pairs.filter(function(p){ return p[1] !== null && p[1] !== undefined && String(p[1]).trim() !== ''; })
      .map(function(p){ return '<tr><th>' + esc(p[0]) + '</th><td>' + esc(p[1]) + '</td></tr>'; }).join('') + '</table>';
  }
  function installHtml(l){
    var lay = install(l); if(!lay) return '<div class="muted">No install drawing for this door type.</div>';
    return '<div class="dd-draw">' + lay.svg + '</div>' +
      (lay.steps && lay.steps.length ? '<div class="dd-steps"><b>Steps</b> <span class="muted">(first draft)</span><br>' + lay.steps.map(function(t, i){ return (i + 1) + '. ' + esc(t); }).join('<br>') + '</div>' : '');
  }
  function jambHtml(op, l){
    var J = root.GidcJambs, F = J.frac, p = J.plan(op, l);
    var fw = J.insideW(p), fh = J.insideH(p), sp = J.shimPlan(p);
    return (p.match ? '<div class="dd-red">' + esc(J.HINGE_NOTE) + '</div>' : '') +
      (p.missing && p.missing.length ? '<div class="dd-note"><b>Not on the jamb sheet:</b> ' + esc(p.missing.join(', ')) + '. Nothing here is guessed.</div>' : '') +
      fields([
        ['Door Type', p.type], ['Swing (Looking Into The Room)', p.swing ? J.SWING[p.swing] || p.swing : 'Missing'],
        ['Jamb Depth', p.jambW ? F(p.jambW) + '"' : 'Missing'], ['Rough Opening', p.openW && p.openH ? F(p.openW) + '" x ' + F(p.openH) + '"' : 'Missing'],
        ['Door Size (Contract)', p.doorW && p.doorH ? F(p.doorW) + '" x ' + F(p.doorH) + '"' + (p.per > 1 ? ' each' : '') : 'Not On The Contract'],
        ['Hinge Size', p.each ? p.size : ''], ['Hinge Qty', p.each ? p.qty + (p.per > 1 ? ' (' + p.each + ' each door)' : '') : ''], ['Backset', '1/4"'],
        ['Pieces', p.dbl ? '2 Hinge Sides + Header' : 'Hinge Side + Strike Side + Header'],
        ['Door Style (Contract)', p.style || 'Not On The Contract'],
        ['Inside Width', fw ? F(fw.max) + '" Max, ' + F(fw.min) + '" Min' : 'No Door Size On The Contract'],
        ['Inside Height', fh ? F(fh) + '" Max' : 'No Door Size On The Contract'],
        ['Shims', (sp.side ? sp.side + ' Each Side, ' : '') + sp.top + ' Across The Top']]) +
      '<h3>Top View · Swing, Looking Into The Room</h3><div class="dd-draw">' + J.topView(p) + '</div>' +
      '<h3>Jamb Layout</h3><div class="dd-draw">' + J.draw(p) + '</div>' +
      '<div class="dd-steps">' + J.notes(p).map(function(x){ return '<div' + (x.red ? ' style="color:#C80000;font-weight:700"' : '') + '>' + esc(x.t) + '</div>'; }).join('') + '</div>' +
      '<h3>Hinge Placement</h3><div class="dd-draw">' + J.detail() + '</div>' +
      '<div class="dd-steps"><b>Steps</b> <span class="muted">(first draft)</span><br>' + J.steps(p).map(function(t, i){ return (i + 1) + '. ' + esc(t); }).join('<br>') + '</div>';
  }
  var css = document.createElement('style');
  var D = '#dwg .dwg-sheet.dwg-doc ';
  css.textContent = '#dwg .dwg-sheet.dwg-doc{display:block;overflow:auto;padding:12px 18px;align-items:initial;justify-content:initial}' +
    D + '.dd-draw{display:flex;justify-content:center;margin:6px 0 12px}' +
    D + '.dd-draw svg{width:100%;max-width:620px;height:auto;max-height:none;display:block}' +
    D + 'h3{font-size:15px;margin:16px 0 4px}' +
    D + 'table.dd-f{border-collapse:collapse;font-size:14px;margin:4px 0 8px;width:auto}' +
    D + 'table.dd-f th{background:none;color:#6E6E76;text-align:left;font-weight:500;padding:3px 16px 3px 0;border:0;white-space:nowrap}' +
    D + 'table.dd-f td{font-weight:700;padding:3px 0;border:0}' +
    D + '.dd-steps{font-size:14px;line-height:1.5;margin:8px 0;max-width:760px}' +
    D + '.dd-red{font-size:15px;font-weight:800;color:#C80000;background:#FDECEC;border:1px solid #F3B4B4;border-radius:8px;padding:8px 10px;margin-bottom:8px}' +
    D + '.dd-note{background:#FFF7E0;border:1px solid #F0D58A;border-radius:8px;padding:8px 10px;margin-bottom:8px;font-size:14px}' +
    '.dwbtns{display:flex;flex-direction:column;gap:4px}';
  document.head.appendChild(css);

  root.GidcDoorDocs = {
    /* the buttons for one door row; i is the row's index */
    buttons: function(h, l, i, info, sheet){
      var dk = root.GidcOrderDrawing ? root.GidcOrderDrawing.kindOf(h, l, info || {}) : 'none';
      var b = [];
      if(!l.gdl) b.push(dk === 'missing' ? '<button class="dwlink none" data-dwm="' + i + '">Manufacturing · Not Made Yet</button>'
                                         : '<button class="dwlink" data-dw="' + i + '">Manufacturing</button>');
      if(install(l)) b.push('<button class="dwlink" data-dwi="' + i + '">Install</button>');
      if(root.GidcJambs && jambOp(sheet, l)) b.push('<button class="dwlink" data-dwj="' + i + '">Jamb</button>');
      return b.length ? '<div class="dwbtns">' + b.join('') + '</div>' : '<span class="note">GDL, None</span>';
    },
    /* a swing door whose Prodim drawing the PRLD robot has not made yet
       (Andrew 24 Dec: "should be available even if it hasn't been
       manufactured"): admins ask the robot for the order's drawings here,
       the same request as Cutting's Make Missing Drawings */
    openMissing: function(h, l, robot, ask){
      var r = robot && robot.req, can = robot && robot.can;
      var st = !r ? '' : !r.done_at ? 'Asked the robot' + (r.tries ? ', try ' + esc(r.tries) : '') + '. It checks about every minute; the drawing shows here once it is made.'
             : r.ok ? 'The robot finished but this drawing is still missing. Check the PRLD file in the job folder.'
             : 'The robot failed: ' + esc(r.message || 'no reason given') + '.';
      var html = '<div class="dd-steps" style="font-size:15px"><b>The Prodim drawing for door ' + esc(l.opening) + ' has not been made yet.</b><br>' +
        'Swing door drawings come from the PRLD robot (Factory Door Pro), the same as on Cutting.</div>' +
        (st ? '<div class="dd-note">' + st + '</div>' : '') +
        (can ? ((!r || r.done_at) ? '<button class="dwlink" id="ddAsk" style="font-size:15px;padding:10px 14px">' + (r ? 'Try Again: ' : '') + 'Make Drawings For Order ' + esc(h.order_no) + '</button>' : '')
             : '<div class="muted">An administrator can press Make Drawings here or on Cutting.</div>');
      root.GidcOrderDrawing.show(l, 'Manufacturing', html);
      var b = document.getElementById('ddAsk');
      if(b) b.onclick = function(){ b.disabled = true; b.textContent = 'Asking…';
        ask().then(function(){ b.textContent = 'Asked. The robot checks about every minute.'; }, function(e){ b.disabled = false; b.textContent = e.message; }); };
    },
    openInstall: function(l){ root.GidcOrderDrawing.show(l, 'Install', installHtml(l)); },
    openJamb: function(l, sheet){ var op = jambOp(sheet, l); if(op) root.GidcOrderDrawing.show(l, 'Jamb', jambHtml(op, l)); }
  };
})(window);
