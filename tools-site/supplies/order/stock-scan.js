/* Scan In Stock (Tools 3.137, Andrew 23 Dec 2026: "Yes. Quickly." to
   scanning boxes into stock as they arrive).

   One button on every Order Supplies list. It opens a scan box that stays
   ready: each box scanned adds one box (its saved box size) to stock and
   shows the item, how many it added and the new on hand number, with
   Undo. If the item is on an open purchase order the box is received
   against it, so a delivery never counts twice (supply_stock_scan,
   sql/supply-barcodes.sql). A code not on any item yet says to tap Add
   Barcode on that item first. */
(function(){
  'use strict';
  var OPEN = false, BUSY = false, LOG = [], WAIT = [];
  function $(id){ return document.getElementById(id); }
  function esc(s){ return String(s == null ? '' : s).replace(/[&<>"']/g, function(c){ return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]; }); }
  function rpc(name, body){
    return GIDCAuth.api('/rest/v1/rpc/' + name, {method: 'POST', body: JSON.stringify(body || {})}).then(function(r){
      return r.text().then(function(t){ var j = null; try { j = t ? JSON.parse(t) : null; } catch(e) {}
        if(!r.ok) throw new Error(String((j && (j.message || j.hint)) || t || ('error ' + r.status)));
        return j; }); });
  }
  var NAMES = {shop: 'Shop Supplies', hardware: 'Hardware', sanding: 'Sanding Supplies', install: 'Install Supplies', painting: 'Painting Supplies', packaging: 'Packaging Materials'};
  var S = function(){ return window.GIDCSupplies; };
  function qt(n, unit){ return S() ? S().qtyText(n, unit) : n + ' ' + (unit || ''); }
  var css = document.createElement('style');
  css.textContent =
    '#scanbox .ss{border:2px solid var(--ink);border-radius:12px;padding:12px 14px;margin:0 0 14px;background:var(--card)}' +
    '#scanbox .ss h3{margin:0 0 8px;font-size:16px;display:flex;justify-content:space-between;align-items:center}' +
    '#scanbox input{width:100%;box-sizing:border-box;font-size:18px;padding:9px 11px;border:2px solid var(--ink);border-radius:8px}' +
    '#scanbox .hint{font-size:13px;color:var(--muted);margin-top:5px}' +
    '#scanbox .it{display:flex;gap:10px;align-items:center;border-top:1px solid var(--rule-soft);padding:9px 0}' +
    '#scanbox .it:first-of-type{border-top:0}' +
    '#scanbox .it img{width:46px;height:46px;object-fit:contain;background:#fff;border-radius:6px;flex:none}' +
    '#scanbox .it .w{flex:1;min-width:0;font-size:14px}' +
    '#scanbox .it .w b{font-size:15px}' +
    '#scanbox .it.good .add{color:var(--ok);font-weight:700}' +
    '#scanbox .it.bad{color:var(--brass)}' +
    '#scanbox .it.undone{opacity:.55}' +
    '#scanbox .it.undone .w b{text-decoration:line-through}';
  document.head.appendChild(css);

  function row(x){
    if(x.bad) return '<div class="it bad"><div class="w">' + esc(x.bad) + '</div></div>';
    var r = x.r, here = S() && S().list() === r.category;
    var h = '<div class="it good' + (x.undone ? ' undone' : '') + '">' +
      (r.photo_url ? '<img src="' + esc(r.photo_url) + '" alt="" onerror="this.remove()">' : '') +
      '<div class="w"><b>' + esc(r.item) + '</b><br><span class="add">+' + esc(qt(r.qty, r.unit)) + '</span>';
    if(x.undone) h += ' · Undone';
    else {
      if(x.onHand != null) h += ' · On hand now <b>' + esc(qt(x.onHand, r.unit)) + '</b>';
      else if(!here) h += ' · On ' + esc(NAMES[r.category] || r.category);
      if(r.pos && r.pos.length) h += '<br><span class="tiny">Received on ' + esc(r.pos.join(', ')) + (Number(r.loose) > 0 ? ', ' + esc(qt(r.loose, r.unit)) + ' more than ordered' : '') + '</span>';
    }
    h += '</div>' + (x.undone ? '' : '<button class="plain small" data-ssundo="' + esc(r.id) + '"' + (x.busy ? ' disabled' : '') + '>' + (x.busy ? '…' : 'Undo') + '</button>') + '</div>';
    return h;
  }
  function paint(){
    var box = $('scanbox'); if(!box) return;
    if(!OPEN){ box.innerHTML = ''; return; }
    /* the scan box is made once and never redrawn, so a fast scanner loses no keys */
    if(!$('ssIn')){
      box.innerHTML = '<div class="ss"><h3>Scan In Stock <button class="plain small" data-ssclose>Done</button></h3>' +
        '<input id="ssIn" inputmode="numeric" autocomplete="off" placeholder="Scan a box">' +
        '<div class="hint" id="ssHint"></div><div id="ssLog" style="margin-top:8px"></div></div>';
      $('ssIn').focus();
    }
    $('ssHint').textContent = 'Each box adds its box size. Boxes on an open order are received against it.' + (BUSY || WAIT.length ? ' Saving…' : '');
    $('ssLog').innerHTML = LOG.map(row).join('');
  }
  /* the on hand number on every line is the newest, after each scan or undo */
  function fresh(){
    var seen = {};
    LOG.forEach(function(x){ if(!x.r) return;
      x.onHand = !seen[x.r.item_id] && S().list() === x.r.category ? S().onHand(x.r.item_id) : null;
      if(!x.undone) seen[x.r.item_id] = 1; });
  }
  function next(){ if(BUSY || !WAIT.length) return; scan(WAIT.shift()); }
  function scan(raw){
    BUSY = true; paint();
    rpc('supply_stock_scan', {p_scan: raw}).then(function(r){
      if(!r || !r.ok){ LOG.unshift({bad: (r && r.message) || 'It did not save. Scan it again.'}); return; }
      var x = {r: r}; LOG.unshift(x);
      return S() ? S().reload().then(fresh) : null;
    }).catch(function(e){ LOG.unshift({bad: e.message}); })
      .then(function(){ BUSY = false; LOG = LOG.slice(0, 30); paint(); next(); });
  }
  function undo(id){
    var x = LOG.filter(function(y){ return y.r && y.r.id === id; })[0]; if(!x || x.busy) return;
    x.busy = true; paint();
    rpc('supply_stock_scan_undo', {p_id: id}).then(function(r){
      x.busy = false;
      if(r && r.ok) x.undone = true; else LOG.unshift({bad: (r && r.message) || 'Could not undo.'});
      return S() ? S().reload().then(fresh) : null;
    }).catch(function(e){ x.busy = false; LOG.unshift({bad: e.message}); }).then(paint);
  }
  document.addEventListener('click', function(e){
    var t = e.target.closest && e.target.closest('#scanin,[data-ssclose],[data-ssundo]'); if(!t) return;
    e.preventDefault(); e.stopPropagation();
    if(t.id === 'scanin'){ OPEN = true; paint(); var b = $('scanbox'); if(b) b.scrollIntoView({block: 'start', behavior: 'smooth'}); }
    else if(t.hasAttribute('data-ssclose')){ OPEN = false; paint(); }
    else undo(t.dataset.ssundo);
  }, true);
  document.addEventListener('keydown', function(e){
    if(!(e.target && e.target.id === 'ssIn') || (e.key !== 'Enter' && e.key !== 'Tab')) return;
    e.preventDefault(); e.stopPropagation();
    var v = e.target.value.trim(); e.target.value = '';
    if(v){ WAIT.push(v); next(); }
  }, true);
})();
