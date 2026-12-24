/* Each door its own date (Andrew 22 Dec 2026: "the delivery date needs a field for each door, the cut date
   will have to stay the same for the entire order as there is only one field in access").
   One list of doors, every door with its own date box filled with its date now. Change any of them and
   press Save once: only the doors that changed are sent, as one entry for a Grinyer admin to approve.
   A quick box puts one date on every door. Shared by Grinyer's page (tools-site/supplier/sup-doors.js)
   and the supplier's page (dealer-portal/supplier-doors.js): the two files must stay the same. */
(function (root) {
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function valOf(d) { return !d ? '' : d.value ? String(d.value).slice(0, 10) : d.value_text || d.text || ''; }
  function isDate(v) { return /^\d{4}-\d{2}-\d{2}$/.test(v || ''); }
  var TEXTS = ['In Stock', 'TBD'];
  function pick(id, v) {
    return '<select class="gdd-t" ' + id + ' style="margin-left:4px"><option value="">or</option>' + TEXTS.map(function (t) { return '<option' + (v === t ? ' selected' : '') + '>' + t + '</option>'; }).join('') + '</select>';
  }
  /* o: {doors: [{key,label,w,h,...}], per: {key: entry}, cell: fn(door) -> html, fmt: fn(value) -> text,
        only: [keys] (optional, show only these), head: text for the date column now (optional),
        start: value to put in the quick box (optional) } */
  function html(o) {
    var ds = (o.doors || []).filter(function (x) { return !o.only || o.only.indexOf(x.key) >= 0; });
    var fmt = o.fmt || function (v) { return v; }, cell = o.cell || function (x) { return esc(x.style || ''); };
    return '<div class="gdd">' +
      '<div class="gdd-all" style="display:flex;gap:6px;flex-wrap:wrap;align-items:center;margin:6px 0 8px">' +
        '<b>Same date for every door:</b> <input type="date" class="gdd-alld" value="' + (isDate(o.start) ? o.start : '') + '">' + pick('', isDate(o.start) ? '' : o.start || '').replace('gdd-t', 'gdd-allt') +
        ' <button type="button" class="btn gdd-fill">Put On Every Door</button></div>' +
      '<table class="gdd-tab"><tr><th>Door</th><th>Style</th><th>Size</th><th>' + esc(o.head || 'Date Now') + '</th><th>New Date</th></tr>' + ds.map(function (x) {
        var v = valOf(o.per && o.per[x.key]);
        return '<tr data-key="' + esc(x.key) + '" data-was="' + esc(v) + '"><td><b>' + esc(x.label) + '</b></td><td style="white-space:normal">' + cell(x) + '</td><td>' + (x.w && x.h ? x.w + ' x ' + x.h : '') + '</td>' +
          '<td>' + (v ? esc(fmt(v)) : '<span class="mu">none yet</span>') + '</td>' +
          '<td style="white-space:nowrap"><input type="date" class="gdd-d" value="' + (isDate(v) ? v : '') + '">' + pick('', isDate(v) ? '' : v) + '</td></tr>';
      }).join('') + '</table><p class="mu gdd-cnt" style="margin:6px 0">No door changed yet.</p></div>';
  }
  function rows(box) { return [].slice.call(box.querySelectorAll('tr[data-key]')); }
  function rowVal(tr) { var d = tr.querySelector('.gdd-d').value, t = tr.querySelector('.gdd-t').value; return d || t || ''; }
  function wire(box, onChange) {
    function mark() {
      var n = 0;
      rows(box).forEach(function (tr) { var ch = rowVal(tr) !== tr.getAttribute('data-was'); tr.style.background = ch ? '#fff4d6' : ''; if (ch) n++; });
      var c = box.querySelector('.gdd-cnt'); if (c) c.textContent = n ? n + ' door' + (n === 1 ? '' : 's') + ' changed. Only ' + (n === 1 ? 'it goes' : 'they go') + ' to Grinyer, as one entry.' : 'No door changed yet.';
      if (onChange) onChange(n);
    }
    rows(box).forEach(function (tr) {
      var d = tr.querySelector('.gdd-d'), t = tr.querySelector('.gdd-t');
      d.addEventListener('input', function () { if (d.value) t.value = ''; mark(); }); d.addEventListener('change', function () { if (d.value) t.value = ''; mark(); });
      t.addEventListener('change', function () { if (t.value) d.value = ''; mark(); });
    });
    var ad = box.querySelector('.gdd-alld'), at = box.querySelector('.gdd-allt');
    ad.addEventListener('change', function () { if (ad.value) at.value = ''; }); at.addEventListener('change', function () { if (at.value) ad.value = ''; });
    box.querySelector('.gdd-fill').onclick = function () {
      var v = ad.value || at.value; if (!v) { ad.focus(); return; }
      rows(box).forEach(function (tr) { tr.querySelector('.gdd-d').value = isDate(v) ? v : ''; tr.querySelector('.gdd-t').value = isDate(v) ? '' : v; });
      mark();
    };
    mark();
  }
  /* what to send: {err} | {all: value} (every door on the order the same new date) | {door_dates: {key: value}, n} */
  function read(box, totalDoors) {
    var rs = rows(box), changed = {}, n = 0, blank = 0, vals = {};
    rs.forEach(function (tr) { var v = rowVal(tr); if (!v) blank++; vals[v] = 1; if (v && v !== tr.getAttribute('data-was')) { changed[tr.getAttribute('data-key')] = v; n++; } });
    if (!n) return { err: 'Change the date of at least one door.' };
    var one = Object.keys(vals);
    if (!blank && one.length === 1 && rs.length === (totalDoors || rs.length)) return { all: one[0], n: n };
    return { door_dates: changed, n: n };
  }
  var api = { html: html, wire: wire, read: read, isDate: isDate };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.GidcDoorDates = api;
})(this);
