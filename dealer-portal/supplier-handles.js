/* GIDC · Supplier Handle Orders shared rules (Tools 3.91, 22 Dec 2026)
   Used by tools.gidc.ca/supplier/handles.html and the supplier page
   (dealers.gidc.ca/supplier.html, an exact copy named supplier-handles.js;
   tests/supplier-core.test.js checks the two are the same file).
   Andrew 22 Dec 2026: handles are due at the shop by the door Cut Date.
   An order with no Cut Date says so and is never On Track.
   Plain functions: no page, no network. */
(function (root) {
  'use strict';
  function key(l) { return [l.type || '', l.handle || '', l.finish || ''].join('|'); }
  /* the same handle (type, model, finish) is one line, with its openings */
  function group(lines) {
    var m = {}, out = [];
    (lines || []).forEach(function (l) {
      var k = key(l);
      if (!m[k]) { m[k] = {key: k, type: l.type || '', handle: l.handle || '', finish: l.finish || '', qty: 0, openings: [], rec: 0}; out.push(m[k]); }
      m[k].qty += +l.qty || 0; if (l.opening) m[k].openings.push(String(l.opening)); if (l.rec) m[k].rec += +l.qty || 0;
    });
    return out;
  }
  function summary(lines) {
    return group(lines).map(function (g) { return g.qty + ' x ' + [g.type, g.handle, g.finish].filter(Boolean).join(' '); });
  }
  function daysBetween(a, b) {
    var p = function (s) { var x = String(s).slice(0, 10).split('-'); return new Date(+x[0], +x[1] - 1, +x[2], 12); };
    return a && b ? Math.round((p(b) - p(a)) / 864e5) : null;
  }
  /* o = {vendor, sent, promised: 'YYYY-MM-DD' | 'In Stock' | 'TBD' | null, shipping, cut, received, dateMissing, today}
     returns {c: 'g'|'y'|'r'|'n'|'b', why, miss} */
  function statusOf(o) {
    var today = o.today, cut = o.cut, p = o.promised;
    if (o.received) return {c: 'b', why: 'Received'};
    if (!o.sent) return {c: 'n', why: 'Not Ordered Yet'};
    if (!o.vendor) return {c: 'n', why: 'Vendor Not Chosen'};
    var dl = cut ? daysBetween(today, cut) : null;
    var cutPast = cut && cut <= today;
    var shipped = /^shipped$/i.test(o.shipping || ''), ready = shipped || /ready/i.test(o.shipping || '') || p === 'In Stock';
    var tag = shipped ? 'Shipped' : /ready/i.test(o.shipping || '') ? 'Ready To Ship' : 'In Stock';
    if (ready) {
      if (!cut) return {c: 'y', why: tag + ', No Cut Date'};
      if (cutPast) return {c: 'r', miss: true, why: tag + ', Not Received, Cut ' + (cut === today ? 'Today' : 'Passed')};
      return {c: 'g', why: tag};
    }
    if (!p || !/^\d{4}-\d\d-\d\d$/.test(p)) {
      var what = o.dateMissing ? 'Date Missing' : p === 'TBD' ? 'Date TBD' : 'No Date Yet';
      if (!cut) return {c: o.dateMissing ? 'r' : 'y', why: what + ', No Cut Date'};
      if (cutPast) return {c: 'r', miss: true, why: what + ', Cut ' + (cut === today ? 'Today' : 'Passed')};
      if (o.dateMissing || dl <= 14) return {c: 'r', why: what + ', Cut In ' + dl + ' Days'};
      return {c: 'y', why: what};
    }
    if (!cut) return {c: 'y', why: 'No Cut Date, Arrives ' + p.slice(5, 7).replace(/^0/, '') + '/' + p.slice(8, 10).replace(/^0/, '')};
    if (p > cut) return {c: 'r', miss: true, why: 'Arrives After The Cut'};
    if (cutPast && p < today) return {c: 'r', miss: true, why: 'Past Due, Not Received'};
    return {c: 'g', why: 'On Track'};
  }
  var api = {group: group, summary: summary, statusOf: statusOf};
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.GidcHandles = api;
})(typeof window !== 'undefined' ? window : this);
