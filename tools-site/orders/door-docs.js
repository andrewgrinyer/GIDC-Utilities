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

  function draftMark(c){
    var g = c.getContext('2d'), w = c.width, h = c.height;
    g.save(); g.translate(w / 2, h / 2); g.rotate(-Math.atan2(h, w));
    g.font = 'bold ' + Math.round(Math.min(w, h) * 0.22) + 'px Arial, sans-serif';
    g.textAlign = 'center'; g.textBaseline = 'middle';
    g.fillStyle = 'rgba(220, 38, 38, 0.22)'; g.fillText('DRAFT', 0, 0);
    g.restore();
    g.save(); g.fillStyle = 'rgba(220, 38, 38, 0.9)'; g.font = 'bold ' + Math.round(w * 0.018) + 'px Arial, sans-serif';
    g.textAlign = 'center'; g.fillText('DRAFT COPY. CONFIRM WITH THE JOB FOLDER BEFORE MEASURING OR INSTALLING.', w / 2, Math.round(w * 0.03)); g.restore();
  }
  root.GidcDoorDocs = {
    /* the buttons for one door row; i is the row's index */
    buttons: function(h, l, i, info, sheet){
      var dk = root.GidcOrderDrawing ? root.GidcOrderDrawing.kindOf(h, l, info || {}) : 'none';
      var b = [];
      if(!l.gdl) b.push(dk === 'missing' ? '<button class="dwlink none" data-dwm="' + i + '">Manufacturing · Not Made Yet</button>'
                                         : '<button class="dwlink" data-dw="' + i + '">Manufacturing</button>');
      if(install(l)) b.push('<button class="dwlink" data-dwi="' + i + '">Install</button>');
      if(root.GidcJambs && jambOp(sheet, l)) b.push('<button class="dwlink" data-dwj="' + i + '">Jamb</button>');
      return b.length ? '<div class="dwbtns">' + b.join('') + '</div>' : '<span class="note">' + (l.gdl ? 'GDL Door, No Drawings' : 'None Yet') + '</span>';
    },
    /* a swing door whose Prodim drawing has not been made yet. Andrew 24 Dec
       asked for the Make Drawings button here to be taken out ("it might pull
       the wrong prld xml files and make wrong doors"): this says so, nothing more. */
    openMissing: function(h, l){
      root.GidcOrderDrawing.show(l, 'Manufacturing', '<div class="dd-steps" style="font-size:15px"><b>The Prodim drawing for door ' + esc(l.opening) +
        ' has not been made yet.</b><br>It shows here once it is in the job folder.</div>');
    },
    /* a closet PDF, every page, marked DRAFT across each page (Andrew 24 Dec "we
       should also mark draft. I'd hate for the drawings to be updated on the server
       and not on the app and have something measured/installed wrong") */
    openCloset: function(f, ck){
      root.GidcOrderDrawing.show({opening: '', location: f.name}, 'Closet', '<div class="muted">Opening the closet drawing\u2026</div>');
      var box = document.querySelector('#dwg .dwg-doc'), top = document.querySelector('#dwg .dwg-top b'), sub = document.querySelector('#dwg .dwg-top > span');
      if(top) top.textContent = 'Closet Drawing';
      if(sub) sub.textContent = f.name;
      ck = ck || {old: true, text: 'Not Yet Checked Against The Job Folder.'};
      var band = document.createElement('div');
      band.style.cssText = 'margin:0 0 12px;padding:10px 14px;border-radius:8px;font-size:15px;border:2px solid ' + (ck.old ? '#dc2626;background:#fef2f2;color:#7f1d1d' : '#f59e0b;background:#fff7ed;color:#7c2d12');
      band.innerHTML = '<b>DRAFT COPY.</b> ' + esc(ck.text) + ' Confirm With The Job Folder Before Measuring Or Installing.';
      root.GIDCAuth.api('/storage/v1/object/authenticated/install-closets/' + String(f.path).split('/').map(encodeURIComponent).join('/'), {cache: 'no-store'})
        .then(function(r){ if(!r.ok) throw new Error('Could not open the closet drawing.'); return r.arrayBuffer(); })
        .then(function(buf){ return root.pdfjsLib.getDocument({data: buf}).promise; })
        .then(function(doc){
          box.innerHTML = ''; box.appendChild(band);
          var chain = Promise.resolve();
          for(var i = 1; i <= doc.numPages; i++) (function(n){ chain = chain.then(function(){ return doc.getPage(n).then(function(pg){
            var vp = pg.getViewport({scale: 2}), c = document.createElement('canvas'); c.width = vp.width; c.height = vp.height;
            c.style.cssText = 'width:100%;max-width:900px;height:auto;display:block;margin:0 auto 12px;border:1px solid #e5e7eb';
            box.appendChild(c);
            return pg.render({canvasContext: c.getContext('2d'), viewport: vp}).promise.then(function(){ draftMark(c); }); }); }); })(i);
          return chain;
        }).catch(function(e){ if(box) box.innerHTML = '<div class="muted">' + esc(e.message) + '</div>'; });
    },
    openInstall: function(l){ root.GidcOrderDrawing.show(l, 'Install', installHtml(l)); },
    openJamb: function(l, sheet){ var op = jambOp(sheet, l); if(op) root.GidcOrderDrawing.show(l, 'Jamb', jambHtml(op, l)); }
  };
})(window);
