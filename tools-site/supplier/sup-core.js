/* GIDC · Supplier Door Orders shared rules (Tools 3.83, 22 Dec 2026)
   Used by the Grinyer page (tools.gidc.ca/supplier/) and Elmira's page
   (dealers.gidc.ca/supplier.html, an exact copy named supplier-core.js;
   tests/supplier-core.test.js checks the two are the same file).

   Andrew 22 Dec 2026:
   - The supplier's date is the day the doors ARRIVE at the shop.
   - The doors are wanted 1 day before the cut date: Need By = cut date less
     1 working day (a Monday cut needs them on the Friday).
   - Green: arrives on or before Need By. Yellow: after Need By but before the
     cut, or no date yet. Red: on or after the cut date (or past and not here).
   - "2/2" on paperwork is 2 feet 2 inches = 26", never a fraction (the size
     reading is the receiving page's match.js, GidcRecv.parseDesc).
   - The date printed on an Elmira confirmation is only the day they made it,
     never a delivery date.
   Everything here is plain functions: no page, no network. */
(function (root) {
  'use strict';
  /* Grinyer is in Toronto: "today" is Toronto's date whatever the device says
     (the coordinator, 22 Dec: a cut on 12/22 read "Cut Today" at 9 PM on 12/21). */
  function today_() {
    try { return new Intl.DateTimeFormat('en-CA', {timeZone: 'America/Toronto', year: 'numeric', month: '2-digit', day: '2-digit'}).format(new Date()); }
    catch (e) { return iso(new Date()); }
  }
  function iso(d) { return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0'); }
  function dt(s) { if (!s) return null; var p = String(s).slice(0, 10).split('-'); return new Date(+p[0], +p[1] - 1, +p[2], 12); }
  function isISO(s) { return /^\d{4}-\d\d-\d\d$/.test(String(s || '')); }
  function addDays(s, n) { var d = dt(s); if (!d) return null; d.setDate(d.getDate() + n); return iso(d); }
  function weekend(d) { return d.getDay() === 0 || d.getDay() === 6; }
  /* n working days after (n < 0: before) a date; weekends skipped */
  function addWork(s, n) {
    var d = dt(s); if (!d) return null;
    var step = n < 0 ? -1 : 1, left = Math.abs(n);
    while (left > 0) { d.setDate(d.getDate() + step); if (!weekend(d)) left--; }
    return iso(d);
  }
  /* working days from a to b (b later = positive) */
  function workBetween(a, b) {
    var x = dt(a), y = dt(b); if (!x || !y) return null;
    var sign = y < x ? -1 : 1, n = 0;
    if (sign < 0) { var t = x; x = y; y = t; }
    while (x < y) { x.setDate(x.getDate() + 1); if (!weekend(x)) n++; }
    return n * sign;
  }
  function daysBetween(a, b) { var x = dt(a), y = dt(b); return x && y ? Math.round((y - x) / 864e5) : null; }
  function settingsFor(list, vendor) {
    var s = (list || []).filter(function (v) { return v.vendor === (vendor || 'Elmira'); })[0] || {};
    return { date_kind: s.date_kind || 'arrival', transit_days: +s.transit_days || 0, need_days: s.need_days == null ? 1 : +s.need_days };
  }
  /* the supplier's date as an arrival date at the shop */
  function arrivalOf(date, set) { if (!isISO(date)) return null; return set.date_kind === 'ship' ? addWork(date, set.transit_days) : date; }
  function needBy(cut, set) { return cut ? addWork(cut, -(set.need_days == null ? 1 : set.need_days)) : null; }

  /* the colour of one order.
     o = { promised: 'YYYY-MM-DD' | 'In Stock' | 'TBD' | null, shipping, cut, received, today, hasSalesOrder, dateMissing }
     returns { c: 'g'|'y'|'r'|'b', why } */
  /* Andrew 22 Dec: Shipped is not received. A full shipment counts like Ready To Ship (red once the cut
     comes and it is not here); a partial follows the back ordered doors' date; partly received says how many. */
  function statusOf(o, set) {
    var s = statusOf1(o, set);
    if (o.received) return s;
    var pre = [];
    if (o.recDoors > 0 && o.doors > o.recDoors) pre.push('Partly Received ' + o.recDoors + ' Of ' + o.doors);
    if (/^partial/i.test(o.shipping || '')) pre.push('Partial Shipped');
    if (pre.length) s.why = pre.join(', ') + ', ' + s.why;
    return s;
  }
  function statusOf1(o, set) {
    var today = o.today || today_();
    if (o.received) return { c: 'b', why: 'Received' };
    var cut = o.cut, need = needBy(cut, set), p = o.promised;
    var ready = /ready|^shipped$/i.test(o.shipping || '') || p === 'In Stock';
    var arr = arrivalOf(p, set);
    var tag = ready ? (/^shipped$/i.test(o.shipping || '') ? 'Shipped' : /ready/i.test(o.shipping || '') ? 'Ready To Ship' : 'In Stock') : '';
    /* Andrew 22 Dec: a confirmation saved with no date is never on time; it follows the cut like any order with no date */
    if (o.dateMissing && !p && !ready) {
      var dm = cut ? daysBetween(today, cut) : null;
      if (cut && cut <= today) return { c: 'r', miss: true, why: 'Date Missing, Cut ' + (cut === today ? 'Today' : 'Passed') };
      if (dm != null && dm <= 21) return { c: 'r', why: 'Date Missing, Cut In ' + dm + ' Days' };
      return { c: 'y', why: 'Date Missing' };
    }
    if (!o.hasSalesOrder && !p) {
      var dl = cut ? daysBetween(today, cut) : null;
      if (dl != null && dl <= 21) return { c: 'r', why: 'No Confirmation, Cut In ' + Math.max(dl, 0) + ' Days' };
      return { c: 'y', why: 'No Confirmation Yet' };
    }
    if (ready) {
      if (cut && cut <= today) return { c: 'r', miss: true, why: tag + ', Not Received, Cut ' + (cut === today ? 'Today' : 'Passed') };
      if (need && need < today) return { c: 'y', why: tag + ', Not Received' };
      return { c: 'g', why: tag };
    }
    if (!arr) {
      if (cut && cut <= today) return { c: 'r', miss: true, why: 'Date TBD, Cut ' + (cut === today ? 'Today' : 'Passed') };
      return { c: 'y', why: 'Date TBD' };
    }
    if (!cut) return { c: 'y', why: 'No Cut Date' };
    if (arr >= cut) return { c: 'r', miss: true, why: 'Misses Cut Date' };
    if (arr < today && need < today && cut <= today) return { c: 'r', miss: true, why: 'Past Due' };
    if (arr <= need) return { c: 'g', why: 'On Track' };
    return { c: 'y', why: 'Behind, Arrives ' + workBetween(need, arr) + ' Working Day' + (workBetween(need, arr) === 1 ? '' : 's') + ' Late' };
  }

  /* suggested schedule after a new arrival date: the original working day
     spacing from arrival to cut, cut to prime, prime to paint, paint to
     packaging, never a cut sooner than need_days working days after arrival */
  function suggestMove(initial, now, newArrival, set) {
    var base = initial && initial.arrival ? initial : now;
    var gap = function (a, b, dflt) { var g = base[a] && base[b] ? workBetween(base[a], base[b]) : null; return g == null || g < 0 ? dflt : g; };
    var min = set.need_days == null ? 1 : set.need_days;
    var g1 = Math.max(gap('arrival', 'cut', min), min);
    var out = { arrival: newArrival };
    out.cut = addWork(newArrival, g1);
    if (weekend(dt(out.cut))) out.cut = addWork(out.cut, 1);
    out.prime = addWork(out.cut, gap('cut', 'prime', 1));
    out.paint = addWork(out.prime, gap('prime', 'paint', 0));
    out.pack = addWork(out.paint, gap('paint', 'pack', 1));
    return out;
  }
  /* which dates need to move: only when the doors would arrive too late for the
     current cut (Andrew: the admin ticks any of them every time anyway) */
  function needsMove(now, newArrival, set) { return !!(now.cut && newArrival && newArrival > needBy(now.cut, set)); }

  /* ---------- reading an order confirmation ----------
     text lines of the PDF (pdf.js items grouped by row, left to right) */
  function parseConfirmation(lines, P) {
    var out = { sales_order: '', confirmation_date: '', po: '', lines: [], supplier: '' };
    var all = lines.join('\n');
    if (/ELMIRA/i.test(all)) out.supplier = 'Elmira';
    for (var i = 0; i < lines.length; i++) {
      var L = lines[i];
      if (/Confirmation\s*#/i.test(L) || /Sales\s*Order\s*#?/i.test(L)) {
        for (var j = i; j < Math.min(lines.length, i + 3); j++) {
          var m = /(\d{4}-\d\d-\d\d|\d{1,2}\/\d{1,2}\/\d{4})\s+(\d{4,7})\b/.exec(lines[j]);
          if (m) { out.confirmation_date = m[1].indexOf('/') > 0 ? (function (x) { var q = x.split('/'); return q[2] + '-' + q[0].padStart(2, '0') + '-' + q[1].padStart(2, '0'); })(m[1]) : m[1]; out.sales_order = m[2]; break; }
          if (!out.sales_order && j > i) { var m2 = /^\s*(\d{4,7})\s*$/.exec(lines[j]); if (m2) { out.sales_order = m2[1]; break; } }
        }
      }
      if (/P\.?\s*O\.?\s*(No|Number|#)/i.test(L) && !out.po) {
        var same = L.replace(/.*P\.?\s*O\.?\s*(No\.?|Number|#)\s*[:#]?\s*/i, '').trim();
        if (same && /[A-Z]/i.test(same) && !/Job Tag/i.test(same)) out.po = same;
        for (var k = i + 1; !out.po && k < Math.min(lines.length, i + 4); k++) {
          var t = lines[k].trim();
          if (t && !/^(Qty|Description|Rate|Total)/i.test(t)) out.po = t;
        }
      }
    }
    out.po = out.po.replace(/\s+/g, ' ').toUpperCase();
    // the item lines: Qty, description, rate, total; a line without a qty continues the one above
    var inItems = false, last = null;
    lines.forEach(function (L) {
      var t = L.trim();
      if (/^Qty\b.*Description/i.test(t)) { inItems = true; return; }
      if (!inItems) return;
      if (/^(HST|GST|PST|Please review|Total|Subtotal|Prepayments|Balance)/i.test(t)) { last = null; if (/^Total|^Balance|^Please/i.test(t)) inItems = false; return; }
      var m = /^(\d+)\s+(.+?)(?:\s+(\$?[\d,]+\.\d{2,3}))?(?:\s+(\$?[\d,]+\.\d{2}))?$/.exec(t);
      if (m && /[A-Za-z]/.test(m[2])) {
        last = { qty: +m[1], desc: m[2].trim() };
        out.lines.push(last);
      } else if (last && t && !/^\$?[\d,.]+$/.test(t)) {
        last.desc += ' ' + t.replace(/\s+\$?[\d,]+\.\d{2,3}(\s+\$?[\d,]+\.\d{2})?$/, '');
      }
    });
    out.lines.forEach(function (l) {
      var d = P ? P.parseDesc(l.desc) : {};
      l.w = d.w; l.h = d.h; l.thick = d.thick; l.door = !!d.door;
      l.core = /HOLLOW\s*CORE|\bHC\b/i.test(l.desc) ? 'HC' : /SOLID\s*CORE|\bSC\b/i.test(l.desc) ? 'SC' : '';
    });
    return out;
  }

  /* ---------- checking it against the Access door lines ----------
     access lines: [{opening, type, style, w, h, thick, core, qty}] */
  function words(s) { return String(s || '').toUpperCase().replace(/[^A-Z0-9 ]+/g, ' ').split(/\s+/).filter(function (w) { return w.length > 2 && !/^(DOOR|LITE|PANEL|THE|AND|WITH)$/.test(w); }); }
  /* shaker (stile and rail) and glass doors are all solid, so a confirmation that does not
     state a core is fine for them (Andrew 22 Dec). Molded doors (Rosario, Kingston...) still
     get "Core Not Stated". A stated core that differs is still flagged. */
  var SOLID_STYLE = /SHAKER|STILE|\bRAIL|\bLITES?\b|GLASS|MIRROR/i;
  function allSolid(style, used) {
    return SOLID_STYLE.test(String(style || '')) || (used.length > 0 && used.every(function (u) { return SOLID_STYLE.test(u.desc || ''); }));
  }

  /* identical doors become one line: same size, core, style (glass is part of the style), thickness.
     How we hang them (swing, bypass, pocket) does not matter to the supplier, so types are listed on the line.
     A line with no size is never merged. Openings keep their numbers. */
  function thickKey(t) { return String(t == null ? '' : t).replace(/["\s]+/g, ''); }
  function groupLines(access) {
    var groups = [];
    (access || []).forEach(function (l) {
      var w = +l.w || 0, h = +l.h || 0;
      var key = w && h ? [w, h, String(l.core || '').toUpperCase(), String(l.style || '').trim().toUpperCase(), thickKey(l.thick)].join('|') : 'one|' + groups.length;
      var g = groups.filter(function (x) { return x.key === key; })[0];
      if (!g) { g = { key: key, w: w, h: h, core: String(l.core || '').toUpperCase(), style: l.style || '', thick: l.thick, type: '', types: [], statuses: [], openings: [], qty: 0 }; groups.push(g); }
      g.openings.push(l.opening); g.qty += +l.qty || 0;
      if (l.type && g.types.indexOf(l.type) < 0) g.types.push(l.type);
      if (l.status && g.statuses.indexOf(l.status) < 0) g.statuses.push(l.status);
      g.type = g.types.join(', ');
    });
    return groups;
  }
  /* every single door on its own (Andrew 22 Dec: "the delivery date needs a field for each door"):
     a line with qty 3 is three doors. key = D<opening>-<n>, the same on Grinyer's page and the supplier's
     (both get the opening numbers); label = "Door 12" or "Door 12 (2 of 3)". Never grouped. */
  function doorsOf(lines) {
    var out = [], used = {};
    (lines || []).forEach(function (l, i) {
      var q = Math.max(1, +l.qty || 1), op = String(l.opening == null || l.opening === '' ? 'L' + (i + 1) : l.opening).trim();
      var base = 'D' + op; if (used[base]) base += '.' + i; used[base] = 1;
      for (var n = 1; n <= q; n++) out.push({ key: base + '-' + n, opening: op, n: n, of: q, label: 'Door ' + op + (q > 1 ? ' (' + n + ' of ' + q + ')' : ''),
        style: l.style || '', type: l.type || '', core: String(l.core || '').toUpperCase(), w: +l.w || 0, h: +l.h || 0, thick: l.thick, rec: !!l.rec, qty: 1 });
    });
    return out;
  }
  /* dates for some doors (Andrew 22 Dec: "an order might be on file except one door might be late.
     The longest lead time drives the overall order lead time"). A date entry with doors: [keys] covers
     only those grouped doors (groupLines keys); none = every door. Each door's date is the latest entry
     (in the order entered) that covers it; the order's date is the latest door date. TBD counts as
     latest, In Stock as earliest. dates: entries in the order entered; pick: which entries count.
     Returns {date: the entry that sets the order date, per: {key: entry}, split: doors differ}. */
  function dateRank(d) { if (!d) return ''; var v = d.value || ''; var t = d.value_text || d.text || ''; return v ? '1' + String(v).slice(0, 10) : t === 'TBD' ? '2' : t ? '0' : ''; }
  /* one door's date out of an entry that gives each door its own date (door_dates {key: date|In Stock|TBD}):
     the same entry (id, status, note) with that door's value */
  function doorEntry(d, v) {
    var e = {}; for (var k in d) e[k] = d[k];
    var isDate = /^\d{4}-\d{2}-\d{2}/.test(v || '');
    e.value = isDate ? v : null; e.value_text = isDate ? null : v || null; e.text = e.value_text; e.entry = d;
    return e;
  }
  /* the value a door date box starts with: YYYY-MM-DD, In Stock, TBD or '' */
  function dateValue(d) { return !d ? '' : d.value ? String(d.value).slice(0, 10) : d.value_text || d.text || ''; }
  function doorDates(dates, groups, pick) {
    var keys = (groups || []).map(function (g) { return g.key; }), per = {}, last = null;
    (dates || []).forEach(function (d) {
      if (pick && !pick(d)) return;
      if (!(d.value || d.value_text || d.text)) return;
      last = d;
      var dd = d.door_dates && typeof d.door_dates === 'object' ? d.door_dates : null;
      var ds = dd ? Object.keys(dd) : d.doors && d.doors.length ? d.doors : null;
      keys.forEach(function (k) { if (!ds || ds.indexOf(k) >= 0) per[k] = dd ? doorEntry(d, dd[k]) : d; });
    });
    if (!keys.length) return { date: last, per: per, split: false };
    var best = null, seen = {};
    keys.forEach(function (k) { var d = per[k]; seen[d ? dateRank(d) : ''] = 1; if (d && (!best || dateRank(d) > dateRank(best))) best = d; });
    // a door no entry covers yet (only some doors were dated) has no date; the order still shows its latest door
    return { date: best || last, per: per, split: Object.keys(seen).length > 1 };
  }
  /* does any entry name only some doors (the order has ever been split)? */
  function isSplit(dates) { return (dates || []).some(function (d) { return d.doors && d.doors.length && d.status !== 'turned_down'; }); }

  /* supplies and hardware: the same item and unit becomes one line */
  function groupItems(items) {
    var out = [];
    (items || []).forEach(function (l) {
      var name = l.supplier_item || l.item || '', key = (String(name).trim().toUpperCase()) + '|' + String(l.unit || '').toUpperCase();
      var g = out.filter(function (x) { return x.key === key; })[0];
      if (!g) { g = { key: key, item: name, unit: l.unit || '', qty: 0, lines: 0 }; out.push(g); }
      g.qty += +l.qty || 0; g.lines++;
    });
    return out;
  }
  function compare(access, conf) {
    var groups = groupLines(access);
    var cl = (conf || []).filter(function (l) { return l.door || (l.w && l.h); }).map(function (l) { return { line: l, left: l.qty }; });
    var rows = [];
    groups.forEach(function (g) {
      var cands = cl.filter(function (c) { return c.left > 0 && c.line.w && Math.abs(c.line.w - g.w) <= 0.25 && Math.abs(c.line.h - g.h) <= 0.25; });
      // prefer the same core, then the same style words
      cands.sort(function (a, b) {
        var sa = (a.line.core && a.line.core === g.core ? 2 : 0) + (words(g.style).some(function (w) { return a.line.desc.toUpperCase().indexOf(w) >= 0; }) ? 1 : 0);
        var sb = (b.line.core && b.line.core === g.core ? 2 : 0) + (words(g.style).some(function (w) { return b.line.desc.toUpperCase().indexOf(w) >= 0; }) ? 1 : 0);
        return sb - sa;
      });
      var got = 0, used = [];
      cands.forEach(function (c) { if (got >= g.qty) return; var take = Math.min(c.left, g.qty - got); c.left -= take; got += take; used.push(c.line); });
      var notes = [], level = 'ok';
      if (!used.length) { notes.push('Not On The Confirmation'); level = 'bad'; }
      else {
        if (got < g.qty) { notes.push('Only ' + got + ' of ' + g.qty); level = 'bad'; }
        var cores = used.map(function (u) { return u.core; });
        if (g.core && cores.some(function (c) { return c && c !== g.core; })) { notes.push('Core Differs'); level = 'bad'; }
        else if (g.core && cores.some(function (c) { return !c; }) && !allSolid(g.style, used)) { notes.push('Core Not Stated (We Ordered ' + (g.core === 'SC' ? 'Solid' : g.core === 'HC' ? 'Hollow' : g.core) + ')'); if (level === 'ok') level = 'warn'; }
        var sw = words(g.style);
        if (sw.length && !used.some(function (u) { return sw.some(function (w) { return u.desc.toUpperCase().indexOf(w) >= 0; }); })) { notes.push('Style Name Differs'); if (level === 'ok') level = 'warn'; }
      }
      rows.push({ group: g, conf: used, got: got, level: level, notes: notes });
    });
    var extra = cl.filter(function (c) { return c.left > 0; }).map(function (c) { return { line: c.line, extra: c.left }; });
    var ordered = groups.reduce(function (n, g) { return n + g.qty; }, 0), found = rows.reduce(function (n, r) { return n + Math.min(r.got, r.group.qty); }, 0);
    return { rows: rows, extra: extra, ordered: ordered, found: found,
             level: rows.some(function (r) { return r.level === 'bad'; }) || extra.length ? 'bad' : rows.some(function (r) { return r.level === 'warn'; }) ? 'warn' : 'ok' };
  }

  /* pdf.js text content -> lines, left to right, top to bottom */
  function textLines(items) {
    var rows = [];
    items.forEach(function (it) {
      if (!it.str || !it.str.trim()) return;
      var y = it.transform[5], x = it.transform[4];
      var r = rows.filter(function (q) { return Math.abs(q.y - y) < 3; })[0];
      if (!r) { r = { y: y, parts: [] }; rows.push(r); }
      r.parts.push({ x: x, s: it.str });
    });
    rows.sort(function (a, b) { return b.y - a.y; });
    return rows.map(function (r) { return r.parts.sort(function (a, b) { return a.x - b.x; }).map(function (p) { return p.s.trim(); }).join('  '); });
  }

  var api = { today: today_, iso: iso, isISO: isISO, addDays: addDays, addWork: addWork, workBetween: workBetween, daysBetween: daysBetween,
              settingsFor: settingsFor, arrivalOf: arrivalOf, needBy: needBy, statusOf: statusOf, suggestMove: suggestMove, needsMove: needsMove,
              parseConfirmation: parseConfirmation, compare: compare, groupLines: groupLines, groupItems: groupItems, doorDates: doorDates, doorsOf: doorsOf, dateValue: dateValue, isSplit: isSplit, dateRank: dateRank, textLines: textLines };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.GidcSup = api;
})(this);
