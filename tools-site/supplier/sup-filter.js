/* GIDC supplier tools: the search bar and filters (Andrew 22 Dec: "door supplier tool needs a
   search bar and filters"). Shared by every supplier page (doors, handles, GDL; staff and the
   supplier's own page). The same file is copied to dealer-portal/supplier-filter.js (tests check
   they match).

   Use:
     var F = GidcFilter.state();                       // keep it for the life of the page
     el.innerHTML = GidcFilter.html(F, opts);          // opts below; render it inside the sticky top bar
     GidcFilter.wire(el, F, opts, function(){ drawList(); });
     rows.filter(function(r){ return GidcFilter.match(F, info(r)); });
     GidcFilter.count(el, shown, total, 'orders');
   opts: {placeholder, statuses: [[key, label], ...], dates: true (cut date range),
          groups: [[key, label], ...] (e.g. Grinyer / CDC / SFD), dateLabel: 'Cut'}
   info(r): {text: [strings searched], keys: [status keys], date: 'YYYY-MM-DD', group: key}
   Search words all have to be found (any order, any field). Status chips: any picked one matches.
   The page decides what stays visible whatever the filter (e.g. the New Dates box). */
(function (root) {
  'use strict';
  var CSS = '.gflt{display:flex;flex-wrap:wrap;gap:6px 8px;align-items:center;width:100%;margin-top:6px}' +
    '.gflt input[type=search]{flex:1 1 260px;min-width:200px;font:inherit;font-size:15px;padding:8px 12px;border:1px solid var(--rule,#D9D6D0);border-radius:9px;background:#fff}' +
    '.gflt .chip{font:inherit;font-size:13px;padding:5px 10px;border:1px solid var(--rule,#D9D6D0);border-radius:999px;background:#fff;color:inherit;cursor:pointer;white-space:nowrap}' +
    '.gflt .chip.on{background:#17171A;border-color:#17171A;color:#fff}' +
    '.gflt .chip b{font-weight:700;margin-left:4px;opacity:.75}' +
    '.gflt select,.gflt input[type=date]{font:inherit;font-size:13px;padding:5px 8px;border:1px solid var(--rule,#D9D6D0);border-radius:9px;background:#fff}' +
    '.gflt .lab{font-size:13px;color:var(--muted,#6E6E76);white-space:nowrap}' +
    '.gflt .cnt{font-size:13px;color:var(--muted,#6E6E76);margin-left:auto;white-space:nowrap}' +
    '.gflt .clr{font:inherit;font-size:13px;padding:5px 12px;border:1px solid #C80000;color:#C80000;background:#fff;border-radius:9px;cursor:pointer}' +
    '.gflt .clr[disabled]{opacity:.35;cursor:default}' +
    '.gflt .brk{flex-basis:100%;height:0}';
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"]/g, function (c) { return {'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;'}[c]; }); }
  function css() { if (!document.getElementById('gflt-css')) { var st = document.createElement('style'); st.id = 'gflt-css'; st.textContent = CSS; document.head.appendChild(st); } }
  function state() { return {q: '', st: {}, from: '', to: '', group: ''}; }
  function active(F) { return !!(F.q.trim() || Object.keys(F.st).some(function (k) { return F.st[k]; }) || F.from || F.to || F.group); }
  function clear(F) { F.q = ''; F.st = {}; F.from = ''; F.to = ''; F.group = ''; }
  function html(F, o) {
    css(); o = o || {};
    var counts = o.counts || {};
    return '<div class="gflt">' +
      '<input type="search" id="find" placeholder="' + esc(o.placeholder || 'Search') + '" value="' + esc(F.q) + '" autocomplete="off">' +
      (o.groups && o.groups.length ? '<select data-f="group"><option value="">All Orders</option>' + o.groups.map(function (g) { return '<option value="' + esc(g[0]) + '"' + (F.group === g[0] ? ' selected' : '') + '>' + esc(g[1]) + '</option>'; }).join('') + '</select>' : '') +
      (o.dates ? '<span class="lab">' + esc(o.dateLabel || 'Cut') + ' From</span><input type="date" data-f="from" value="' + esc(F.from) + '"><span class="lab">To</span><input type="date" data-f="to" value="' + esc(F.to) + '">' : '') +
      '<span class="cnt" data-f="count"></span><button type="button" class="clr" data-f="clear"' + (active(F) ? '' : ' disabled') + '>Clear</button>' +
      (o.statuses && o.statuses.length ? '<span class="brk"></span>' + o.statuses.map(function (s) {
        return '<button type="button" class="chip' + (F.st[s[0]] ? ' on' : '') + '" data-st="' + esc(s[0]) + '">' + esc(s[1]) + (counts[s[0]] != null ? '<b>' + counts[s[0]] + '</b>' : '') + '</button>'; }).join('') : '') +
      '</div>';
  }
  function wire(el, F, o, changed) {
    var q = el.querySelector('#find'), clr = el.querySelector('[data-f=clear]');
    function upd() { if (clr) clr.disabled = !active(F); changed(); }
    if (q) q.oninput = function () { F.q = this.value; upd(); };
    el.querySelectorAll('[data-st]').forEach(function (b) { b.onclick = function () { var k = b.getAttribute('data-st'); F.st[k] = !F.st[k]; b.classList.toggle('on', !!F.st[k]); upd(); }; });
    ['from', 'to', 'group'].forEach(function (k) { var i = el.querySelector('[data-f=' + k + ']'); if (i) i.onchange = function () { F[k] = this.value; upd(); }; });
    if (clr) clr.onclick = function () { clear(F); if (q) q.value = ''; el.querySelectorAll('[data-st]').forEach(function (b) { b.classList.remove('on'); });
      ['from', 'to', 'group'].forEach(function (k) { var i = el.querySelector('[data-f=' + k + ']'); if (i) i.value = ''; }); upd(); };
  }
  function norm(s) { return String(s == null ? '' : s).toUpperCase().replace(/\s+/g, ' '); }
  function match(F, info) {
    info = info || {};
    var words = norm(F.q).trim().split(' ').filter(Boolean);
    if (words.length) { var t = norm((info.text || []).join(' | ')); if (!words.every(function (w) { return t.indexOf(w) >= 0; })) return false; }
    var picked = Object.keys(F.st).filter(function (k) { return F.st[k]; });
    if (picked.length && !(info.keys || []).some(function (k) { return picked.indexOf(k) >= 0; })) return false;
    if (F.from || F.to) { var d = String(info.date || '').slice(0, 10); if (!d) return false; if (F.from && d < F.from) return false; if (F.to && d > F.to) return false; }
    if (F.group && info.group !== F.group) return false;
    return true;
  }
  function count(el, shown, total, noun) {
    var c = el && el.querySelector('[data-f=count]'); if (!c) return;
    c.textContent = shown === total ? total + ' ' + (noun || 'orders') : shown + ' of ' + total + ' ' + (noun || 'orders');
  }
  /* dealer orders: the P.O. starts with the dealer code (CDC Jacobs 9405); Grinyer's own orders have none.
     A code is a 2 to 4 letter first word seen on at least two P.O.s of three or more words. */
  function dealerCodes(pos) {
    var n = {};
    (pos || []).forEach(function (p) { var t = norm(p).trim().split(' '); if (t.length >= 3 && /^[A-Z]{2,4}$/.test(t[0])) n[t[0]] = (n[t[0]] || 0) + 1; });
    return Object.keys(n).filter(function (k) { return n[k] >= 2; }).sort();
  }
  function groupOf(po, codes) { var t = norm(po).trim().split(' '); return t.length >= 2 && codes.indexOf(t[0]) >= 0 ? t[0] : 'GRINYER'; }
  root.GidcFilter = {state: state, html: html, wire: wire, match: match, count: count, active: active, clear: clear, dealerCodes: dealerCodes, groupOf: groupOf};
  if (typeof module !== 'undefined') module.exports = root.GidcFilter;
})(typeof window !== 'undefined' ? window : this);
