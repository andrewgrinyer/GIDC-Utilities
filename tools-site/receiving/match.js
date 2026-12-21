/* GIDC Receiving · reading a packing slip and matching it to an Access order
   (Tools 3.38, Andrew 20 Dec 2026). No page code here, so tests can run it
   in node (tests/receiving-match.js).

   P.O. No. (Andrew 20 Dec): dealer code + order last name + house number,
   for example "CDC MUKHOPADHYAYA 1110". Dealer jobs in Access have
   LastName "CDC Mukhopadhyaya" and FirstName "1110". No dealer code means a
   Grinyer order: "SMITH 44" = LastName Smith, house number 44 of Address1.

   Sizes on an Elmira slip: "Door 1-3/8 x 2/4 x 8/0 1-Panel Primed Shaker"
   = 1 3/8 thick, 2 feet 4 (28") wide, 8 feet 0 (96") high. Plain inches
   ("28 x 80") are read too.

   Each slip line is matched to doors (Access DoorOrderPanels) on the order:
   up to Ordered doors; the first Invoiced of them are received, the rest
   back ordered (Andrew: back ordered doors stay Ordered). A door already
   received (here, or Access already past Ordered) is never matched again.

   GDL (Andrew 20 Dec): Concept SGA packing slips for Grinyer Door Line sets
   (Access DoorProductTypeID 3). Customer Order "SHAMS 77" is the P.O. Each
   slip line is one SET for one opening, "OPENING; 42 3/4" X 80 1/4"", and is
   matched to the GDL door line with that opening (DoorOpeningWidth/Height);
   all doors of that line are received together. */
(function (root) {
  'use strict';

  function norm(s) { return String(s == null ? '' : s).toUpperCase().replace(/[^A-Z0-9 ]+/g, ' ').replace(/\s+/g, ' ').trim(); }
  function letters(s) { return String(s == null ? '' : s).toUpperCase().replace(/[^A-Z]/g, ''); }
  function houseNo(s) { var m = /^\s*(\d+)/.exec(String(s == null ? '' : s)); return m ? m[1] : ''; }

  /* dealer codes known from the orders themselves: "CDC Mukhopadhyaya" -> CDC */
  function dealerCodes(orders) {
    var set = {};
    (orders || []).forEach(function (o) {
      var t = norm(o.last_name).split(' ');
      if (t.length >= 2 && /^[A-Z]{2,4}$/.test(t[0]) && /^\d+[A-Z]?$/.test(String(o.first_name || '').trim())) set[t[0]] = true;
    });
    return set;
  }

  function parsePO(po, codes) {
    var t = norm(po).split(' ').filter(Boolean);
    var out = { code: '', last: '', number: '', raw: String(po || '') };
    if (!t.length) return out;
    if (t.length >= 2 && codes && codes[t[0]]) out.code = t.shift();
    var nums = t.filter(function (x) { return /^\d+[A-Z]?$/.test(x); });
    out.number = nums.length ? nums[nums.length - 1] : '';
    out.last = t.filter(function (x) { return !/^\d/.test(x); }).join(' ');
    return out;
  }

  /* orders ranked for a P.O. Best first; score 0 to 10. */
  function findOrders(po, orders) {
    var codes = dealerCodes(orders), p = parsePO(po, codes), want = letters(p.last);
    var out = [];
    (orders || []).forEach(function (o) {
      var t = norm(o.last_name).split(' '), code = '', last;
      if (t.length >= 2 && codes[t[0]]) { code = t[0]; last = t.slice(1).join(' '); } else last = t.join(' ');
      var L = letters(last), s = 0;
      if (!want || want.length < 3 || !L) return;   // "A" off a stray mark named every A order (21 Dec)
      if (L === want) s += 6;
      else if ((L.indexOf(want) === 0 || want.indexOf(L) === 0) && Math.min(L.length, want.length) >= 3) s += 4;
      else if (L.length >= 5 && lev(L, want, L.length >= 8 ? 2 : 1) <= (L.length >= 8 ? 2 : 1)) s += 4;   // a letter misread: KENOALL for KENDALL
      else if (want.length >= 5 && L.length >= 5 && (L.indexOf(want.slice(0, 5)) !== -1 || want.indexOf(L.slice(0, 5)) !== -1)) s += 2;
      else return;
      if (p.code && code === p.code) s += 2; else if (p.code !== code) s -= 2;
      var num = code ? String(o.first_name || '').trim().toUpperCase() : houseNo(o.address1);
      if (p.number && num && num === p.number) s += 2; else if (p.number && num) s -= 1;
      out.push({ order: o, score: s });
    });
    out.sort(function (a, b) { return b.score - a.score || String(b.order.sales_date || '').localeCompare(String(a.order.sales_date || '')); });
    return { po: p, list: out };
  }

  function frac(s) {   // "1-3/8" "1 3/8" "1.375" "3/8"
    s = String(s || '').trim();
    var m = /^(\d+)(?:[-\s]+(\d+)\/(\d+))?$/.exec(s); if (m) return +m[1] + (m[2] ? +m[2] / +m[3] : 0);
    m = /^(\d+)\/(\d+)$/.exec(s); if (m) return +m[1] / +m[2];
    m = /^\d*\.\d+$/.exec(s); if (m) return +s;
    return null;
  }
  function feetInches(s) {   // "2/4" = 28, "8/0" = 96, "2/10" = 34
    var m = /^(\d)\/(\d{1,2})$/.exec(String(s || '').trim());
    if (m && +m[2] < 12) return +m[1] * 12 + +m[2];
    return null;
  }

  var STYLE_WORDS = ['SHAKER', 'FLUSH', 'LOUVER', 'LOUVRE', 'GLASS', 'LITE', 'MIRROR', 'PLANK', 'BARN', 'ARCH', 'COLONIST', 'CRAFTSMAN', 'MODERN', 'SMOOTH', 'TEXTURED'];
  function styleKey(s) {
    var u = norm(s), k = [];
    var m = /(\d+)\s*(?:PANEL|PNL|P\b)/.exec(u); if (m) k.push(m[1] + 'P');
    STYLE_WORDS.forEach(function (w) { if (u.indexOf(w) !== -1) k.push(w === 'LOUVRE' ? 'LOUVER' : w); });
    return k;
  }

  /* one slip description -> { door, thick, w, h, style, key } */
  function parseDesc(d) {
    var s = String(d || ''), u = s.toUpperCase();
    var out = { door: false, thick: null, w: null, h: null, style: '', key: [], gdl: false };
    var g = /OPENING\s*[;:,.]?\s*(\d+(?:[-\s]+\d+\/\d+)?)\s*["\u201d'`]*\s*X\s*(\d+(?:[-\s]+\d+\/\d+)?)/.exec(u);
    if (g) {   // a Concept SGA GDL set: the opening it was made for
      out.gdl = true; out.w = frac(g[1].replace(/-/g, ' ')); out.h = frac(g[2].replace(/-/g, ' '));
      out.door = out.w > 8 && out.h > 40;
      out.style = u.slice(0, g.index).replace(/^\s*\d{6,}\w*\s+/, '').replace(/\s+/g, ' ').trim();
      return out;
    }
    // inch marks: Elmira also writes "Door 1-3/8 x 26" x 80" Flush" (21 Dec, CDC Sheehy slip)
    u = u.replace(/["\u201c\u201d\u2033]/g, ' ').replace(/\s+/g, ' ');
    var m = /(\d+(?:[-\s]\d+\/\d+)?|\d*\.\d+)\s*X\s*(\d{1,2}\/\d{1,2}|\d+(?:\.\d+)?(?:[-\s]\d+\/\d+)?)\s*X\s*(\d{1,2}\/\d{1,2}|\d+(?:\.\d+)?(?:[-\s]\d+\/\d+)?)/.exec(u);
    var rest = u;
    if (m) {
      var t = frac(m[1]), a = feetInches(m[2]), b = feetInches(m[3]);
      if (a == null) a = frac(m[2]); if (b == null) b = frac(m[3]);
      if (t != null && t < 3) { out.thick = t; out.w = a; out.h = b; }
      else { out.w = t; out.h = a; }          // "28 x 80 x 1-3/8"? unlikely; keep first two as w x h
      rest = u.slice(m.index + m[0].length);
    } else {
      m = /(\d{1,2}\/\d{1,2}|\d+(?:\.\d+)?)\s*X\s*(\d{1,2}\/\d{1,2}|\d+(?:\.\d+)?)/.exec(u);
      if (m) { out.w = feetInches(m[1]); if (out.w == null) out.w = +m[1]; out.h = feetInches(m[2]); if (out.h == null) out.h = +m[2]; rest = u.slice(m.index + m[0].length); }
    }
    out.door = /\bDOOR|SLAB|BIFOLD|BI FOLD|BYPASS/.test(u) && out.w > 8 && out.h > 40;
    out.style = rest.replace(/#\s*\d+/g, '').replace(/\s+/g, ' ').trim();
    out.key = styleKey(rest);
    return out;
  }

  var BIFOLD = [3, 11];
  /* every door on the order with the widths and heights a supplier may call it */
  function doorsOf(order, received) {
    var out = [];
    (order && order.lines || []).forEach(function (l) {
      var ps = l.panels || [];
      var past = /^(Received|Cut|Initial Sanded|Primed|Final Sanded|Painted|Final QC Completed|Quality Hold|Hardware Installed|Ready for Install|Repaint)/i.test(l.status || '');
      var gdl = +l.product === 3;
      var ws = gdl ? [l.open_w] : [l.order_w, l.cut_w, l.resized_w], hs = gdl ? [l.open_h] : [l.order_h, l.cut_h, l.resized_h];
      if (!gdl && BIFOLD.indexOf(l.type_id) !== -1 && l.order_w > 0) { ws.push(l.order_w / 2, l.order_w / 4, (l.order_w - 0.5) / 2); }
      ws = ws.filter(function (v) { return v > 0; }); hs = hs.filter(function (v) { return v > 0; });
      ps.forEach(function (p) {
        out.push({ panel: p.id, line: l.id, opening: l.opening, position: p.position || '', number: p.number,
                   type: l.type || '', type_id: l.type_id, status: l.status || '', style: p.style || l.style || l.style_list || '',
                   key: styleKey((p.style || '') + ' ' + (l.style || '') + ' ' + (l.style_list || '')),
                   thick: frac(String(l.thick || '').replace(/["”]/g, '').trim()),
                   ws: ws, hs: hs, gdl: gdl, done: past || !!(received && received[p.id]) });
      });
    });
    return out;
  }
  function doorName(d) { return 'Door ' + d.opening + (d.position && d.position !== 'A' ? d.position : (d.position === 'A' && /double|bifold|bypass/i.test(d.type) ? 'A' : '')); }
  function sizeText(d) { var F = function (v) { return Math.round(v * 1000) / 1000; }; return (d.ws[0] ? F(d.ws[0]) : '?') + ' x ' + (d.hs[0] ? F(d.hs[0]) : '?'); }

  /* how well door d fits slip line p: null = does not fit */
  function fit(p, d) {
    if (p.w == null || p.h == null) return null;
    if (!!p.gdl !== !!d.gdl) return null;
    if (p.gdl) {   // a GDL set is made to the opening: the same opening, within 1/2"
      var gw = Math.abs(p.w - (d.ws[0] || 0)), gh = Math.abs(p.h - (d.hs[0] || 0));
      return gw <= 0.5 && gh <= 0.5 ? gw + gh * 0.5 : null;
    }
    var bw = null, bh = null;
    d.ws.forEach(function (w) { var x = p.w - w; if (x >= -0.5 && x <= 2.5 && (bw === null || Math.abs(x) < Math.abs(bw))) bw = x; });
    d.hs.forEach(function (h) { var x = p.h - h; if (x >= -0.5 && x <= 3.5 && (bh === null || Math.abs(x) < Math.abs(bh))) bh = x; });
    if (bw === null || bh === null) return null;
    var s = Math.abs(bw) + Math.abs(bh) * 0.5;
    if (p.thick != null && d.thick != null && Math.abs(p.thick - d.thick) > 0.05) s += 4;
    if (p.key.length && d.key.length) { var same = p.key.filter(function (k) { return d.key.indexOf(k) !== -1; }).length; if (!same) s += 1.5; }
    return s;
  }

  /* the slip against the order. received = { panelId: true } already received here */
  function matchSlip(read, order, received) {
    var doors = doorsOf(order, received), used = {};
    var lines = (read && read.lines || []).map(function (l, i) {
      var p = parseDesc(l.description);
      var ordered = l.ordered != null ? Math.max(0, Math.round(l.ordered)) : (l.invoiced != null ? Math.round(l.invoiced) : 1);
      var invoiced = l.invoiced != null ? Math.max(0, Math.round(l.invoiced)) : ordered;
      if (invoiced > ordered) ordered = invoiced;
      return { i: i, description: l.description, ordered: ordered, invoiced: invoiced, parsed: p, door: p.door, gdl: p.gdl, sets: 0, picks: [], short: 0, unsure: !!l.unsure };
    });
    // lines with fewest fitting doors go first, so a common size never takes a rare one's door
    var order_ = lines.filter(function (x) { return x.door; }).map(function (x) {
      x.cands = doors.filter(function (d) { return !d.done; }).map(function (d) { return { d: d, s: fit(x.parsed, d) }; })
        .filter(function (c) { return c.s !== null; }).map(function (c) { c.exact = c.s < 0.6; return c; }).sort(function (a, b) { return a.s - b.s || String(a.d.opening).localeCompare(String(b.d.opening), undefined, { numeric: true }); });
      return x;
    }).sort(function (a, b) { return a.cands.length - b.cands.length; });
    // pass 1: the same size (a supplier ships the size that was ordered); pass 2: near sizes, for what is left
    [function (c) { return c.exact; }, function (c) { return !c.exact; }].forEach(function (which) {
      order_.forEach(function (x) {
        x.cands.forEach(function (c) {
          if (!which(c) || used[c.d.panel]) return;
          if (x.gdl) {   // one set = every door of that GDL line
            if (x.sets >= x.ordered) return;
            var set = x.sets++;
            doors.forEach(function (d) { if (d.line === c.d.line && !d.done && !used[d.panel]) { used[d.panel] = true; x.picks.push({ panel: d.panel, received: false, set: set }); } });
            return;
          }
          if (x.picks.length >= x.ordered) return;
          used[c.d.panel] = true;
          x.picks.push({ panel: c.d.panel, received: false });
        });
      });
    });
    order_.forEach(function (x) {
      x.picks.forEach(function (pk, k) { pk.received = (x.gdl ? pk.set : k) < x.invoiced; });
      x.short = x.ordered - (x.gdl ? x.sets : x.picks.length);   // doors (GDL: sets) on the slip with no door found on the order
      delete x.cands;
    });
    return { lines: lines, doors: doors };
  }

  /* the text read off the photo on the phone (Tesseract, page mode 6, no AI;
     Andrew 20 Dec: the 10 second AI read was too slow). An Elmira row reads
     "1   Door 1-3/8 x 2/2 x 8/0 1-Panel Primed Shaker #8401   1":
     Ordered, description, Invoiced. orders = the open orders, to find the P.O. */
  /* a Concept SGA slip (GDL sets). Row under the headings:
     "007153.001   607533 | SHAMS 77   25/09/26  09/09/26" = Customer Nb, Order Nb,
     Customer Order (the P.O.), Delivery Date, Date (day/month/year). Each set:
     "048513201W2200  48" X 80-1/2" 2P TRAD.(1026)   1.  EA" / "SLID CLEAR MIR WHITE
     LAMINATED" / "OPENING; 42 3/4" X 80 1/4"". The quantity sits under the shop's
     tick marks and reads badly, so a set counts 1 unless "2." etc reads clearly. */
  function parseConcept(text, raw, orders) {
    var out = { supplier: 'Concept SGA', slip_no: '', slip_date: '', po: '', job_tag: '', lines: [], local: true, gdl: true };
    var m = /PACKING\s*SLIP\s*[\r\n]+[^0-9\r\n]*(\d{5,7})\b/i.exec(text) || /PACKING\s*SLIP\s+(\d{5,7})\b/i.exec(text);
    if (m) out.slip_no = m[1];
    raw.forEach(function (l) {
      if (out.po) return;
      var r = /\b\d{3,7}\.\d{3}\s+\W*\d{4,8}\W*\s+(.*)$/.exec(l); if (!r) return;
      var rest = r[1].replace(/[\[\]|]/g, ' ');
      var d = rest.match(/\b(\d\d)\/(\d\d)\/(\d\d)\b/g);
      if (d) { var q = /(\d\d)\/(\d\d)\/(\d\d)/.exec(d[d.length - 1]); out.slip_date = '20' + q[3] + '-' + q[2] + '-' + q[1]; }
      var p = /^\s*([A-Za-z][A-Za-z .'&-]*?\s+\d{1,6}[A-Za-z]?)(?=\s|$)/.exec(rest);
      out.po = (p ? p[1] : rest.split(/\s{2,}|\d\d\/\d\d\/\d\d/)[0]).replace(/\s+/g, ' ').trim();
    });
    if (!out.po) {   // fall back: the line that best names an open order
      var best = null;
      raw.forEach(function (l) { var t = l.trim(); if (!t || t.length > 60 || /OPENING/i.test(t)) return;
        var top = findOrders(t, orders || []).list[0]; if (top && (!best || top.score > best.sc)) best = { sc: top.score, po: t }; });
      if (best && best.sc >= 4) out.po = best.po.replace(/\s{2,}/g, ' ');
    }
    raw.forEach(function (l, i) {
      if (!/OPENING\s*[;:,.]?\s*\d/i.test(l)) return;
      var prev = [], k = i - 1;
      while (k >= 0 && prev.length < 2 && !/OPENING/i.test(raw[k])) { if (raw[k].trim()) prev.unshift(raw[k]); k--; }
      var head = prev.filter(function (x) { return /\d+\s*["\u201d]?\s*X\s*\d/i.test(x); })[0] || prev[0] || '';
      var q = /\s(\d{1,2})\.\s+EA\b/i.exec(head), n = q ? +q[1] : 1;
      var clean = function (x) { return x.replace(/[|\[\]]/g, ' ').replace(/\s+\.?\s*EA\b.*$/i, '').replace(/\s(?:\d{1,2}\.?|ol|o1|l)\s*$/i, '').replace(/^\s*\d{6,}\w*\s+/, '').replace(/[»«]/g, ' ').replace(/\s+[.\-]\s*$/, '').replace(/\s+/g, ' ').trim(); };
      var desc = prev.map(clean).concat([clean(l.replace(/(OPENING.*?X\s*\d+(?:\s+\d+\/\d+)?\s*["\u201d]?).*$/i, '$1'))]).filter(Boolean).join(' ');
      out.lines.push({ ordered: n, invoiced: n, description: desc, gdl: true, unsure: n > 1 });
    });
    return out;
  }

  function parseText(text, orders) {
    var raw = String(text || '').split(/\r?\n/).map(function (l) { return l.replace(/[|]/g, ' ').replace(/\s+$/, ''); });
    if (/CONCEPT\s*SGA/i.test(text || '') || /OPENING\s*[;:]\s*\d/i.test(text || '')) return parseConcept(text, raw, orders);
    var out = { supplier: /ELMIRA/i.test(text) ? 'Elmira Door + Trim' : '', slip_no: '', slip_date: '', po: '', job_tag: '', lines: [], local: true };
    var m = /(20\d\d-\d\d-\d\d)\s+(\d{4,7})\b/.exec(text || '');
    if (m) { out.slip_date = m[1]; out.slip_no = m[2]; }
    // the P.O.: the line after "P.O. No.", else whichever line best names an open order
    var best = null;
    raw.forEach(function (l, i) {
      // the whole line, and each column of it (Job Tag and P.O. No. sit side by side, 21 Dec)
      var parts = [l.trim()].concat(l.trim().split(/\s{3,}/).length > 1 ? l.trim().split(/\s{3,}/) : []);
      parts.forEach(function (t) {
        t = t.trim(); if (!t || t.length > 60 || /door\s+\d/i.test(t)) return;
        var f = findOrders(t, orders || []), top = f.list[0];
        var after = i > 0 && /P\s*\.?\s*O\s*\.?\s*N/i.test(raw[i - 1] || '') ? 2 : 0;
        var sc = (top ? top.score : 0) + after;
        if (top && (!best || sc > best.sc)) best = { sc: sc, po: t };
      });
    });
    if (best && best.sc >= 4) out.po = best.po.replace(/\s{2,}/g, ' ');
    // else the line under "P.O. No.", but only if it looks like a name and a number:
    // Andrew 21 Dec saw "aki lh 2ei" shown as the P.O. (a smudge read as letters)
    if (!out.po) raw.forEach(function (l, i) {
      var t = l.trim().replace(/\s{2,}/g, ' ');
      if (!out.po && i > 0 && /P\s*\.?\s*O\s*\.?\s*No/i.test(raw[i - 1]) && /[A-Za-z]{4,}/.test(t) && /(^|\s)\d{1,6}[A-Za-z]?(\s|$)/.test(t)) out.po = t;
    });
    raw.forEach(function (l) {
      var t = l.replace(/^[^0-9A-Za-z]+/, '');
      var r = /^(\d{1,3})\s+(.*?\S)\s{2,}(\d{1,3})\s*$/.exec(t) || /^(\d{1,3})\s+(.*?[A-Za-z#].*?\S)\s+(\d{1,3})\s*$/.exec(t);
      if (r && parseDesc(r[2]).door) { out.lines.push({ ordered: +r[1], invoiced: +r[3], description: r[2].replace(/\s{2,}/g, ' ') }); return; }
      r = /^(\d{1,3})\s+(.*\S)\s*$/.exec(t);
      if (r && parseDesc(r[2]).door) { out.lines.push({ ordered: +r[1], invoiced: null, unsure: true, description: r[2].replace(/\s{2,}/g, ' ') }); return; }
      if (parseDesc(t).door) out.lines.push({ ordered: null, invoiced: null, unsure: true, description: t.replace(/\s{2,}/g, ' ') });
    });
    return out;
  }

  /* when the P.O. was not read: the open orders whose waiting doors fit the slip's
     lines, most lines first. GDL openings are typed to the 1/8", so a GDL slip
     whose every set fits one order only names that order (auto = true). */
  function ordersBySizes(read, orders, received) {
    var want = (read && read.lines || []).filter(function (l) { return parseDesc(l.description).door; }).length, out = [];
    if (!want) return out;
    (orders || []).forEach(function (o) {
      var m = matchSlip(read, o, received), n = m.lines.filter(function (x) { return x.door && x.picks.length && !x.short; }).length;
      if (n) out.push({ order: o, n: n, full: n === want, score: 0, bySize: true });
    });
    out.sort(function (a, b) { return b.n - a.n; });
    if (out.length && out[0].full && (out.length < 2 || out[1].n < out[0].n) && (read.gdl || want >= 3)) out[0].auto = true;
    return out;
  }

  /* Andrew 21 Dec: the order was hard to find. When the P.O. line does not
     name an order clearly, look through the WHOLE text read off the photo:
     an order scores when its last name is there (a letter or two misread is
     forgiven on longer names), its house number is there, and its dealer
     code. auto = one clear winner. */
  function lev(a, b, max) {
    if (Math.abs(a.length - b.length) > max) return max + 1;
    var prev = [], cur, i, j;
    for (j = 0; j <= b.length; j++) prev[j] = j;
    for (i = 1; i <= a.length; i++) {
      cur = [i]; var low = i;
      for (j = 1; j <= b.length; j++) { cur[j] = Math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1)); if (cur[j] < low) low = cur[j]; }
      if (low > max) return max + 1;
      prev = cur;
    }
    return prev[b.length];
  }
  function findInText(text, orders) {
    var U = String(text || '').toUpperCase();
    var toks = U.split(/[^A-Z0-9]+/).filter(Boolean), wordSet = {}, numSet = {};
    toks.forEach(function (t) {
      if (/^\d+[A-Z]?$/.test(t)) numSet[t] = true;
      else if (/\d/.test(t) && /^[0-9OILSZB]+$/.test(t)) numSet[t.replace(/O/g, '0').replace(/[IL]/g, '1').replace(/S/g, '5').replace(/Z/g, '2').replace(/B/g, '8')] = true;   // "L5" read for 15
      else if (/^[A-Z]{3,}$/.test(t)) wordSet[t] = true;
      var m = /^([A-Z]{3,})(\d+)$/.exec(t); if (m) { wordSet[m[1]] = true; numSet[m[2]] = true; }   // "KENDALL15" run together
    });
    var words = Object.keys(wordSet), codes = dealerCodes(orders), out = [];
    (orders || []).forEach(function (o) {
      var t = norm(o.last_name).split(' '), code = '';
      if (t.length >= 2 && codes[t[0]]) code = t.shift();
      var names = t.filter(function (w) { return /^[A-Z]{3,}$/.test(w); });
      if (!names.length) return;
      var sc = 0;
      names.forEach(function (n) {
        if (wordSet[n]) { sc += 6; return; }
        var tol = n.length >= 8 ? 2 : n.length >= 5 ? 1 : 0, best = 9;
        if (tol) words.forEach(function (w) { if (best > 1) { var d = lev(n, w, tol); if (d < best) best = d; } });
        if (best <= tol) sc += best === 1 ? 4 : 3;
      });
      if (!sc) return;
      var num = code ? String(o.first_name || '').trim().toUpperCase() : houseNo(o.address1);
      if (num && numSet[num]) sc += 3;
      if (code && wordSet[code]) sc += 1;
      out.push({ order: o, score: sc, inText: true });
    });
    out.sort(function (a, b) { return b.score - a.score; });
    if (out.length && out[0].score >= 7 && (out.length < 2 || out[0].score - out[1].score >= 2)) out[0].auto = true;
    return out;
  }

  /* what the Receive button sends */
  function decisions(m) {
    var panels = [], back = [];
    m.lines.forEach(function (x) {
      x.picks.forEach(function (pk) {
        if (pk.received) panels.push(pk.panel);
        else back.push({ panel: pk.panel, description: x.description });
      });
    });
    return { panels: panels, back: back };
  }

  var api = { norm: norm, dealerCodes: dealerCodes, parsePO: parsePO, findOrders: findOrders, parseDesc: parseDesc,
              doorsOf: doorsOf, parseText: parseText, ordersBySizes: ordersBySizes, findInText: findInText, doorName: doorName, sizeText: sizeText, fit: fit, matchSlip: matchSlip, decisions: decisions, frac: frac };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.GidcRecv = api;
})(this);
