/* Order Details: the drawing for one door (Andrew 23 Dec 2026: "I do not
   like that it links you to the cutting app. I want a link at each door that
   opens the drawing").

   Look only. Nothing here scans, ticks or changes anything. The drawing is
   the same one Cutting shows:
     swing doors   the Prodim PDF from the job folder (cut_files, Storage
                   bucket cut-drawings), the Active or Passive page of a double
     bifold, bypass, pivot, barn, pocket   our own drawing, made by the same
                   code Cutting uses (/cutting/drawings.js)
   The rules below are copied from the Cutting screen (ourSheet, sizeOf,
   banner); a change there should be made here too.

   Needs /cutting/drawings.js and pdf.js loaded first, and the order page's
   GIDCAuth for the signed in fetch. */
(function(root){
  var D = root.GidcDrawings, F = D.frac;
  if (root.pdfjsLib) root.pdfjsLib.GlobalWorkerOptions.workerSrc = '/cutting/pdfjs-worker-3.11.174.min.js';
  var SWING = [1, 2, 7, 8], DOUBLE = [2, 7, 8], BIFOLD = [3, 11], BYPASS = [4], PIVOT = [9, 10];
  function inList(a, v){ return a.indexOf(v) !== -1; }
  function esc(s){ return String(s == null ? '' : s).replace(/[&<>"']/g, function(c){ return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]; }); }
  function coreWord(c){ c = String(c || '').toUpperCase(); return /^H|HOLLOW/.test(c) ? 'HOLLOW CORE' : /^S|SOLID/.test(c) ? 'SOLID CORE' : (c ? c + ' CORE' : 'CORE NOT SET'); }
  function thick(t){ return String(t || '').replace(/\s+"/, '"').trim(); }
  function styleOf(l){ var p = (l.panels || [])[0]; return (p && p.style) || l.style_list || 'STYLE NOT SET'; }
  function finger(l){ return l.handle_type_id === 6 || /finger pull round/i.test(l.handle_type || '') ? 'Round'
                           : l.handle_type_id === 7 || /finger pull square/i.test(l.handle_type || '') ? 'Square' : null; }
  function has(list, l){ return (list || []).some(function(n){ return String(n).trim() === String(l.opening).trim(); }); }
  function nameParts(h){
    var c = String(h.client || ''), i = c.indexOf(','), last = (i < 0 ? c : c.slice(0, i)).trim(), first = i < 0 ? '' : c.slice(i + 1).trim();
    var street = String(String(h.address || '').split(',')[0] || '').trim();
    var dealer = /^\d+[A-Za-z]?$/.test(first), no = '';
    if (dealer) no = first;
    else { var m = street.match(/^(\d+[A-Za-z]?)(?:\s*-\s*(\d+[A-Za-z]?))?\b/); if (m) no = (m[2] || m[1]).toUpperCase(); }
    return [last, dealer ? '' : first, no].filter(Boolean).join(', ');
  }
  function niceDay(d){ if (!d) return ''; var x = new Date(d + 'T12:00:00');
    return ['Sun','Mon','Tue','Wed','Thu','Fri','Sat'][x.getDay()] + ' ' + x.getDate() + ' ' + ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'][x.getMonth()] + ' ' + x.getFullYear(); }

  function sizeOf(l){
    var t = l.type_id;
    if (inList(BIFOLD, t)) { var b = D.bifoldFromLine(l); if (b) return { w: b.panelW[0], h: b.height }; if (l.cut_w > 0) return { w: l.cut_w, h: l.cut_h }; }
    if (inList(BYPASS, t) || t === 5 || t === 6) return { w: l.cut_w > 0 ? l.cut_w : l.order_w, h: l.cut_h > 0 ? l.cut_h : l.order_h };
    if (inList(PIVOT, t)) return { w: l.resized_w > 0 ? l.resized_w : l.order_w, h: l.resized_h > 0 ? l.resized_h : l.order_h };
    return { w: l.order_w || 0, h: l.order_h || 0 };
  }
  function banner(l, info){
    var bits = [String(l.type || 'DOOR').toUpperCase() + (l.qty > 1 && inList(BYPASS, l.type_id) ? ' ' + l.qty + ' DOORS' : ''), coreWord(l.core) + ' ' + thick(l.thick), styleOf(l).toUpperCase()];
    if (l.restile) bits.push('RE-STILE');
    if (inList(BYPASS, l.type_id) && finger(l)) bits.push('FINGER PULL ' + finger(l).toUpperCase());
    if (inList(BYPASS, l.type_id) && Number((l.panels || []).length || l.qty) === 3 && has(info.mid, l)) bits.push('MIDDLE DOOR FINGER PULLS');
    return bits.join('  ·  ');
  }
  /* our own drawing (Cutting's ourSheet) */
  function ourSheet(h, l, info){
    var t = l.type_id, ps = l.panels || [], letters = ps.map(function(p){ return p.position || '?'; });
    var base = { project: nameParts(h), job: h.order_no, cutDate: niceDay(h.cut), doorName: l.opening + ' (' + (l.type || '') + ')',
                 location: l.location || '', banner: banner(l, info) };
    if (inList(BIFOLD, t)) {
      var b = D.bifoldFromLine(l);
      if (!b) return null;
      base.blank = b.q + ' x ' + F(l.order_w) + ' bifold (factory ' + F(b.factoryW / b.q) + ' x ' + F(l.order_h - 1) + ' each)';
      base.panels = b.panels; base.nominalW = b.nominalW; base.factoryW = b.factoryW; base.openingW = b.openingW; base.height = b.height;
      base.factoryH = l.order_h - 1; base.offH = b.offH;
      base.pins = ps.filter(function(p){ return p.pin; }).map(function(p){ return p.position; });
      if (has(info.mini_valance, l) && l.open_w > 0) { base.trim = D.miniValance(l.open_w); base.banner += '  ·  TOP MINI VALANCE'; }
      return D.bifold(base);
    }
    var sz = sizeOf(l);
    if (!(sz.w > 0 && sz.h > 0)) return null;
    base.blank = (l.qty || 1) + ' x ' + F(l.order_w || 0) + ' x ' + F(l.order_h || 0);
    if (inList(BYPASS, t)) {
      base.doors = ps.length || l.qty || 2; base.letters = letters.length ? letters : null; base.panelW = sz.w; base.height = sz.h; base.finger = finger(l);
      base.midPulls = base.doors === 3 && has(info.mid, l);
      base.trim = D.trimFromLine(l, has(info.build_down, l)); if (base.trim.buildDown) base.banner += '  ·  VALANCE BUILD DOWN';
      return D.bypass(base);
    }
    base.doors = ps.length || l.qty || 1; base.letters = letters.length ? letters : null; base.panelW = sz.w; base.height = sz.h;
    if (inList(PIVOT, t)) { if (l.resized_w > 0 && l.order_w > l.resized_w) base.blankW = l.order_w; return D.pivot(base); }
    base.footer = 'Finished size.';
    if (t === 5 && l.cut_w > 0 && l.order_w > l.cut_w) base.blankW = l.order_w;
    return D.plain(base);
  }

  function pdfPath(h, l, info){
    var f = info.files || {}, a = h.order_id + '/' + l.opening + '.pdf', b = h.order_id + '/' + String(l.opening).toUpperCase() + '.pdf';
    return f.hasOwnProperty(a) ? a : f.hasOwnProperty(b) ? b : null;
  }
  /* what the door's link says, before it is opened */
  function kindOf(h, l, info){
    if (l.gdl) return 'none';
    if (inList(SWING, l.type_id)) return pdfPath(h, l, info) ? 'pdf' : 'missing';
    return 'ours';
  }

  var pdfs = {};
  function getPdf(path, sha){
    var k = path + '#' + (sha || '');
    if (!pdfs[k]) pdfs[k] = root.GIDCAuth.api('/storage/v1/object/authenticated/cut-drawings/' + path.split('/').map(encodeURIComponent).join('/') + '?v=' + encodeURIComponent(sha || ''), { cache: 'no-store' })
      .then(function(r){ if (!r.ok) throw new Error('Could not open the drawing.'); return r.arrayBuffer(); })
      .then(function(buf){ return root.pdfjsLib.getDocument({ data: buf }).promise; })
      .then(function(doc){
        var ns = []; for (var i = 1; i <= doc.numPages; i++) ns.push(i);
        return Promise.all(ns.map(function(i){ return doc.getPage(i).then(function(pg){ return pg.getTextContent().then(function(tc){ return { n: i, text: tc.items.map(function(t){ return t.str; }).join(' ') }; }); }); }))
          .then(function(texts){ return { doc: doc, texts: texts }; });
      });
    pdfs[k].catch(function(){ delete pdfs[k]; });
    return pdfs[k];
  }
  function pageName(t){ return /\(\s*Active\s*\)/i.test(t.text) ? 'Active' : /\(\s*Passive\s*\)/i.test(t.text) ? 'Passive' : 'Page ' + t.n; }
  function drawPage(p, n, holder, tabs){
    tabs.innerHTML = p.texts.length > 1 ? p.texts.map(function(t){ return '<button class="' + (t.n === n ? 'on' : '') + '" data-pg="' + t.n + '">' + pageName(t) + '</button>'; }).join('') : '';
    Array.prototype.forEach.call(tabs.querySelectorAll('[data-pg]'), function(b){ b.onclick = function(){ drawPage(p, +b.getAttribute('data-pg'), holder, tabs); }; });
    return p.doc.getPage(n).then(function(page){
      var vp = page.getViewport({ scale: 1 }), scale = Math.min(3, Math.max(1.5, (holder.clientHeight * 2) / vp.height));
      var v2 = page.getViewport({ scale: scale }), c = document.createElement('canvas');
      c.width = v2.width; c.height = v2.height;
      return page.render({ canvasContext: c.getContext('2d'), viewport: v2 }).promise.then(function(){ holder.innerHTML = ''; holder.appendChild(c); });
    });
  }

  function close(){ var o = document.getElementById('dwg'); if (o) o.remove(); document.removeEventListener('keydown', onKey); }
  function onKey(e){ if (e.key === 'Escape') close(); }
  /* open the drawing of door l over the order page */
  function open(h, l, info){
    close();
    var o = document.createElement('div'); o.id = 'dwg';
    o.innerHTML = '<div class="dwg-box"><div class="dwg-top"><b>Door ' + esc(l.opening) + '</b> <span>' + esc([l.location, l.type, styleOf(l)].filter(Boolean).join(' · ')) + '</span>' +
      '<span class="dwg-tabs"></span><button class="grey" data-close>Close</button></div><div class="dwg-sheet"><div class="muted">Opening the drawing…</div></div></div>';
    document.body.appendChild(o);
    o.addEventListener('click', function(e){ if (e.target === o || e.target.hasAttribute('data-close')) close(); });
    document.addEventListener('keydown', onKey);
    var holder = o.querySelector('.dwg-sheet'), tabs = o.querySelector('.dwg-tabs');
    var k = kindOf(h, l, info);
    if (k === 'none') { holder.innerHTML = '<div class="muted">GDL doors come finished from Concept SGA. We make no drawing for them.</div>'; return; }
    if (k === 'missing') { holder.innerHTML = '<div class="muted">No drawing for door ' + esc(l.opening) + ' in the job folder yet.</div>'; return; }
    if (k === 'ours') {
      var svg = ourSheet(h, l, info);
      holder.innerHTML = svg || '<div class="muted">Not enough sizes in Access to draw this door.</div>';
      return;
    }
    var path = pdfPath(h, l, info);
    getPdf(path, info.files[path]).then(function(p){
      var n = 1;
      if (inList(DOUBLE, l.type_id)) p.texts.forEach(function(t){ if (n === 1 && /\(\s*Active\s*\)/i.test(t.text)) n = t.n; });
      return drawPage(p, n, holder, tabs);
    }).catch(function(e){ holder.innerHTML = '<div class="muted">' + esc(e.message) + '</div>'; });
  }

  /* any other drawing of door l (install layout, jamb) as a page that scrolls */
  function show(l, what, html){
    close();
    var o = document.createElement('div'); o.id = 'dwg';
    o.innerHTML = '<div class="dwg-box"><div class="dwg-top"><b>Door ' + esc(l.opening) + ' · ' + esc(what) + '</b> <span>' + esc([l.location, l.type, styleOf(l)].filter(Boolean).join(' · ')) + '</span>' +
      '<span class="dwg-tabs"></span><button class="grey" data-close>Close</button></div><div class="dwg-sheet dwg-doc">' + html + '</div></div>';
    document.body.appendChild(o);
    o.addEventListener('click', function(e){ if (e.target === o || e.target.hasAttribute('data-close')) close(); });
    document.addEventListener('keydown', onKey);
  }

  root.GidcOrderDrawing = { open: open, show: show, kindOf: kindOf, close: close };
})(window);
