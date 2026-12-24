/* Bar codes on every materials item (Tools 3.136, Andrew 23 Dec 2026).
   Tools 3.135 put Add Barcode on hinge cards: "a simple button and then a
   text field to enter the scan and a save button showing it worked", with
   "the photo of the hardware item" on the card. 3.136: "All items in
   materials need to have the option to scan them in", so every card on
   every Order Supplies list has it.

   Add Barcode opens one text box with the cursor in it and a box size
   (how many come in one box, asked once here, hinges 2). Scan (the
   scanner's Enter saves) or type, Save, green Saved. A code already on
   another item says which one and is never moved; a wrong one is removed
   with its x. Hardware that is on Pick Hardware lists (hinges, tracks,
   rollers, floor guides, finger pulls, flush bolts, mag catches, bifold
   knobs) is saved there too, so picking ticks that box by itself
   (supply_code_add, sql/supply-barcodes.sql). The card shows the product
   photo from barcodelookup.com when they have one. No stock changes. */
(function(){
  'use strict';
  var CODE = (new URLSearchParams(location.search).get('c') || 'shop').toLowerCase();
  var BY = null, OPEN = null, NOTE = {}, PACK = {}, TYPED = '', BUSY = false;
  function $(id){ return document.getElementById(id); }
  function esc(s){ return String(s == null ? '' : s).replace(/[&<>"']/g, function(c){ return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]; }); }
  function rpc(name, body){
    return GIDCAuth.api('/rest/v1/rpc/' + name, {method: 'POST', body: JSON.stringify(body || {})}).then(function(r){
      return r.text().then(function(t){ var j = null; try { j = t ? JSON.parse(t) : null; } catch(e) {}
        if(!r.ok) throw new Error(String((j && (j.message || j.hint)) || t || ('error ' + r.status)));
        return j; }); });
  }
  var css = document.createElement('style');
  css.textContent =
    '.bc{border-top:1px solid var(--rule-soft);margin:0 0 10px;padding-top:8px;font-size:13.5px}' +
    '.bc .ph{display:block;width:100%;max-height:120px;object-fit:contain;background:#fff;border-radius:8px;margin:0 0 6px}' +
    '.bc .code{display:flex;align-items:center;gap:6px;margin:2px 0}' +
    '.bc .code b{font-variant-numeric:tabular-nums;font-weight:600}' +
    '.bc .x{border:0;background:none;color:var(--brass);font-size:18px;line-height:1;cursor:pointer;padding:0 4px}' +
    '.bc .bcr{display:flex;gap:6px;margin-top:6px}' +
    '.bc input.pk{flex:none;width:64px;text-align:center}' +
    '.bc label.pkl{display:flex;align-items:center;gap:6px;font-size:13px;color:var(--muted);margin-top:6px}' +
    '.bc input{flex:1;min-width:0;font-size:16px;padding:7px 9px;border:2px solid var(--ink);border-radius:8px}' +
    '.bc .good{background:var(--ok-soft);color:var(--ok);font-weight:700;padding:7px 9px;border-radius:8px;margin-top:6px}' +
    '.bc .bad{background:var(--brass-soft);color:var(--brass);padding:7px 9px;border-radius:8px;margin-top:6px}';
  document.head.appendChild(css);

  function block(id){
    var it = BY[id], photo = null;
    it.codes.forEach(function(c){ if(!photo && c.photo_url) photo = c.photo_url; });
    var n = NOTE[id], h = (photo ? '<img class="ph" src="' + esc(photo) + '" alt="" onerror="this.remove()">' : '') +
      it.codes.map(function(c){ return '<div class="code">Bar code <b>' + esc(c.digits) + '</b>' + (+c.pack !== 1 ? ' <span class="tiny">(' + (+c.pack) + ' a box)</span>' : '') +
        '<button class="x" title="Remove this bar code" data-bcx="' + esc(c.code) + '" data-bci="' + esc(id) + '">&times;</button></div>'; }).join('');
    if(OPEN === id) h += '<label class="pkl">How many in one box <input id="bcPk" class="pk" inputmode="decimal" value="' + esc(PACK[id] != null ? PACK[id] : +it.pack) + '"' + (BUSY ? ' disabled' : '') + '></label>' +
      '<div class="bcr"><input id="bcIn" inputmode="numeric" autocomplete="off" placeholder="Scan or type the bar code" value="' + esc(TYPED) + '"' + (BUSY ? ' disabled' : '') + '>' +
      '<button class="save small" data-bcsave="' + esc(id) + '"' + (BUSY ? ' disabled' : '') + '>' + (BUSY ? 'Saving…' : 'Save') + '</button><button class="plain small" data-bcno>Cancel</button></div>';
    else h += '<div class="bcr"><button class="plain small" data-bcadd="' + esc(id) + '">Add Barcode</button></div>';
    if(n) h += '<div class="' + n.cls + '">' + esc(n.text) + '</div>';
    return h;
  }
  function paint(only){
    if(!BY) return;
    var WAS = document.activeElement && document.activeElement.id;
    Array.prototype.forEach.call(document.querySelectorAll('#stock .sc[data-card]'), function(card){
      var id = card.dataset.card; if(!BY[id] || (only && only !== id)) return;
      var b = card.querySelector('.bc');
      if(!b){ b = document.createElement('div'); b.className = 'bc'; var acts = card.querySelector(':scope > .acts'); card.insertBefore(b, acts); }
      b.innerHTML = block(id);
    });
    var f = $(WAS === 'bcPk' ? 'bcPk' : 'bcIn'); if(f && !BUSY) f.focus();
  }
  function load(){
    return rpc('supply_codes_list', {p_category: CODE}).then(function(list){
      if(!list) return;
      BY = {}; list.forEach(function(x){ BY[x.item_id] = x; }); paint();
    }).catch(function(){ /* not allowed or not installed: cards stay as they are */ });
  }
  function save(id){
    var f = $('bcIn'), raw = f ? f.value.trim() : ''; if(!raw || BUSY) return;
    var pk = $('bcPk'), pack = pk ? parseFloat(pk.value) : NaN;
    if(!(pack > 0 && pack < 100000)){ NOTE[id] = {cls: 'bad', text: 'Put how many come in one box.'}; paint(id); return; }
    PACK[id] = pack;
    var digits = raw.replace(/\D/g, ''); BUSY = true; NOTE[id] = null; paint(id);
    /* the photo first, looked up once and kept, then the code is saved with it */
    var look = /^\d{8}$|^\d{12,14}$/.test(digits)
      ? GIDCAuth.api('/functions/v1/hw-code-lookup', {method: 'POST', body: JSON.stringify({code: digits})}).catch(function(){ return null; })
      : Promise.resolve(null);
    look.then(function(){ return rpc('supply_code_add', {p_item: id, p_scan: raw, p_pack: pack}); }).then(function(r){
      BUSY = false;
      if(r && r.ok){ NOTE[id] = {cls: 'good', text: '✓ ' + (r.already ? 'Already saved' : 'Saved') + ': ' + r.digits + (r.already ? '.' : ', ' + (+r.pack) + ' in a box.') + (r.pick ? ' Pick Hardware counts this box by itself now.' : '')}; OPEN = null; TYPED = ''; delete PACK[id]; }
      else NOTE[id] = {cls: 'bad', text: (r && r.message) || 'It did not save. Try again.'};
      return load();
    }).catch(function(e){ BUSY = false; NOTE[id] = {cls: 'bad', text: e.message}; paint(id); });
  }
  document.addEventListener('click', function(e){
    var t = e.target.closest && e.target.closest('[data-bcadd],[data-bcsave],[data-bcno],[data-bcx]'); if(!t) return;
    e.preventDefault(); e.stopPropagation();
    if(t.dataset.bcadd || t.hasAttribute('data-bcno')) TYPED = '';
    if(t.dataset.bcadd){ var was = OPEN; OPEN = t.dataset.bcadd; NOTE[OPEN] = null; if(was && was !== OPEN) paint(was); paint(OPEN); }
    else if(t.dataset.bcsave) save(t.dataset.bcsave);
    else if(t.hasAttribute('data-bcno')){ var o = OPEN; OPEN = null; if(o) paint(o); }
    else if(t.dataset.bcx){
      var id = t.dataset.bci;
      if(!confirmBox(t)) return;
      rpc('supply_code_remove', {p_code: t.dataset.bcx}).then(function(){ NOTE[id] = {cls: 'good', text: 'Bar code removed.'}; return load(); })
        .catch(function(err){ NOTE[id] = {cls: 'bad', text: err.message}; paint(id); });
    }
  }, true);
  /* the x asks once: first tap turns it into "Remove?" */
  function confirmBox(btn){ if(btn.dataset.sure) return true; btn.dataset.sure = '1'; btn.textContent = 'Remove?'; btn.style.fontSize = '13px'; return false; }
  document.addEventListener('keydown', function(e){
    if(e.target && (e.target.id === 'bcIn' || e.target.id === 'bcPk') && e.key === 'Enter' || e.target && e.target.id === 'bcIn' && e.key === 'Tab'){ e.preventDefault(); e.stopPropagation(); save(OPEN); }
  }, true);
  /* keep what was typed when the page redraws the cards */
  document.addEventListener('input', function(e){
    if(e.target && e.target.id === 'bcPk' && OPEN) PACK[OPEN] = e.target.value;
    if(e.target && e.target.id === 'bcIn') TYPED = e.target.value;
  }, true);
  /* the page redraws the stock cards often; put the bar codes back each time */
  var stock = $('stock');
  if(stock) new MutationObserver(function(){ paint(); }).observe(stock, {childList: true});
  GIDCAuth.whoami().then(function(me){ if(me) load(); });
})();
