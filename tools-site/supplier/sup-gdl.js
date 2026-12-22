/* GIDC · Concept SGA (GDL) supplier order rules (22 Dec 2026)
   Andrew 22 Dec 2026:
   - "GDL doors need to come 5 days before the install date. If no install
     date they should arrive at the paint date if the order has doors; if not
     we should have to enter a day." The 5 days are read as WORKING days and
     are a setting (sup_settings need_days for Concept SGA, gdl).
   - SGA's date is the day the GDL doors arrive at the shop (the Delivery Date
     in Access, Grinyer Door Line product).
   - A delivery date that has passed with the doors not received is red, never
     On Track (coordinator, 22 Dec: same as the door tool).
   Uses GidcSup (sup-core.js) for dates. Plain functions: no page, no network. */
(function (root) {
  'use strict';
  var S = root.GidcSup || (typeof require === 'function' ? require('./sup-core.js') : null);

  /* the Need By date of one GDL order and where it came from.
     a = sup_access row {install, paint}; typed = the date staff typed (or null) */
  function needOf(a, set, typed) {
    var days = set && set.need_days != null ? +set.need_days : 5;
    if (a && a.install) return { date: S.addWork(a.install, -days), from: 'install', why: days + ' working day' + (days === 1 ? '' : 's') + ' before the install (' + a.install + ')' };
    /* a paint date is only ever on the order's door product: it means the order also has doors */
    if (a && a.paint) return { date: a.paint, from: 'paint', why: 'the order\u2019s Paint Date (no install booked)' };
    if (typed) return { date: typed, from: 'typed', why: 'typed by staff (no install, no doors on the order)' };
    return { date: null, from: 'none', why: 'no install and no doors on the order: enter a Need By date' };
  }

  /* o = { promised: 'YYYY-MM-DD' | 'In Stock' | 'TBD' | null, shipping, need, received, today, doors, recDoors, dateMissing }
     returns { c: 'g'|'y'|'r'|'b', why, miss } */
  function statusOf(o) {
    var s = status1(o);
    if (o.received) return s;
    var pre = [];
    if (o.recDoors > 0 && o.doors > o.recDoors) pre.push('Partly Received ' + o.recDoors + ' Of ' + o.doors);
    if (/^partial/i.test(o.shipping || '')) pre.push('Partial Shipped');
    if (pre.length) s.why = pre.join(', ') + ', ' + s.why;
    return s;
  }
  function status1(o) {
    var today = o.today || S.today(), need = o.need, p = o.promised;
    if (o.received) return { c: 'b', why: 'Received' };
    var shipped = /^shipped$/i.test(o.shipping || ''), ready = /ready/i.test(o.shipping || '') || p === 'In Stock';
    if (shipped || ready) {
      var tag = shipped ? 'Shipped' : /ready/i.test(o.shipping || '') ? 'Ready To Ship' : 'In Stock';
      if (need && need < today) return { c: 'r', miss: true, why: tag + ', Not Received, Need By Passed' };
      return { c: 'g', why: tag };
    }
    if (S.isISO(p) && p < today) {
      var n = S.daysBetween(p, today);
      return { c: 'r', miss: true, why: 'Delivery Passed ' + n + ' Day' + (n === 1 ? '' : 's') + ' Ago, Not Received' };
    }
    if (o.dateMissing && !p) return need && need <= today ? { c: 'r', miss: true, why: 'Date Missing, Need By Passed' } : { c: 'y', why: 'Date Missing' };
    if (!S.isISO(p)) {
      if (need && need <= today) return { c: 'r', miss: true, why: 'No Delivery Date, Need By Passed' };
      return { c: 'y', why: p ? 'Date ' + p : 'No Delivery Date Yet' };
    }
    if (!need) return { c: 'y', why: 'Need By Missing, Enter A Date' };
    if (p > need) return { c: 'r', miss: true, why: 'Arrives ' + S.workBetween(need, p) + ' Working Day' + (S.workBetween(need, p) === 1 ? '' : 's') + ' After Need By' };
    return { c: 'g', why: 'On Track' };
  }

  var api = { needOf: needOf, statusOf: statusOf };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.GidcGdl = api;
})(this);
