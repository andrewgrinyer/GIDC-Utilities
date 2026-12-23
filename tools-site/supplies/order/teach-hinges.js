/* Teach Hinge Bar Codes (Tools 3.134, Andrew 23 Dec 2026).
   "We need the option to teach hinges, it does not recognize the Onward
   codes, so let's do this through the inventory tool. Once scan and it goes
   in. We can use the photo from the UPC code site."

   Order Supplies, Hardware only. Scan a hinge box once (hand scanner or the
   phone camera), tap its size, corner and finish, and the code is saved
   (hw_teach_hinge, sql/order-page.sql 7e). Pick Hardware then ticks that box
   by itself. Codes already scanned on an order that nothing knew are listed,
   so they can be taught without scanning again. The photo and name come
   from barcodelookup.com (hw-code-lookup, looked up once and kept).
   Teaching changes no stock. Matte Black hinges stand in for Aged Bronze. */
(function(){
  'use strict';
  var CODE = (new URLSearchParams(location.search).get('c') || 'shop').toLowerCase();
  if(CODE !== 'hardware') return;
  var C = window.GidcScan, T = {open: false, choices: null, waiting: [], taught: [], cur: null, msg: null, cam: null};
  function $(id){ return document.getElementById(id); }
  function esc(s){ return String(s == null ? '' : s).replace(/[&<>"']/g, function(c){ return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]; }); }
  function rpc(name, body){
    return GIDCAuth.api('/rest/v1/rpc/' + name, {method: 'POST', body: JSON.stringify(body || {})}).then(function(r){
      return r.text().then(function(t){ var j = null; try { j = t ? JSON.parse(t) : null; } catch(e) {}
        if(!r.ok) throw new Error(String((j && (j.message || j.hint)) || t || ('error ' + r.status)).replace(/^./, function(c){ return c.toUpperCase(); }));
        return j; }); });
  }
  function beep(ok){
    try { var a = beep.a = beep.a || new (window.AudioContext || window.webkitAudioContext)(), o = a.createOscillator(), g = a.createGain();
      o.frequency.value = ok ? 1200 : 300; g.gain.value = 0.15; o.connect(g); g.connect(a.destination); o.start(); o.stop(a.currentTime + (ok ? 0.12 : 0.45)); } catch(e) {}
  }

  var css = document.createElement('style');
  css.textContent =
    '.th{background:var(--card);border:1px solid var(--rule);border-radius:12px;padding:13px 15px;margin:0 0 16px}' +
    '.th h2{margin:0;font-size:17px;display:flex;align-items:center;gap:10px;flex-wrap:wrap}' +
    '.th .n{color:var(--muted);font-size:13px;font-weight:400}' +
    '.th .box{display:flex;gap:12px;align-items:center;margin:12px 0 6px}' +
    '.th .box img{width:84px;height:84px;object-fit:contain;border:1px solid var(--rule);border-radius:8px;background:#fff}' +
    '.th .pick{display:flex;flex-wrap:wrap;gap:8px;margin:6px 0 10px}' +
    '.th .lbl{font-size:13px;font-weight:700;margin-top:8px}' +
    '.th .ok{background:var(--ok-soft);color:var(--ok);padding:9px 11px;border-radius:9px;font-size:14px;margin:10px 0}' +
    '.th .bad{background:var(--brass-soft);color:var(--brass);padding:9px 11px;border-radius:9px;font-size:14px;margin:10px 0}' +
    '.th table{width:100%;border-collapse:collapse;font-size:13.5px;margin-top:6px}' +
    '.th td{border-top:1px solid var(--rule-soft);padding:6px 6px;vertical-align:middle}' +
    '.th td img{width:44px;height:44px;object-fit:contain}' +
    '.th video{width:100%;max-width:420px;border-radius:10px;background:#000;margin-top:8px}';
  document.head.appendChild(css);
  var host = document.createElement('div'); host.className = 'th'; host.id = 'teachHinges';
  var panel = $('panel'); panel.parentNode.insertBefore(host, panel.nextSibling);

  function draw(){
    if(!T.choices){ host.innerHTML = ''; return; }
    var h = '<h2>Teach Hinge Bar Codes <span class="n">scan a hinge box once, Pick Hardware knows it from then on. Stock does not change.</span>' +
      '<button class="plain small" id="thOpen">' + (T.open ? 'Close' : 'Open') + '</button></h2>';
    if(!T.open){ host.innerHTML = h; wire(); return; }
    h += '<div class="pick"><button class="plain small' + (T.cam ? ' on' : '') + '" id="thCam">' + (T.cam ? 'Stop Camera' : 'Use Camera') + '</button>' +
      '<span class="n" style="align-self:center">or scan with the hand scanner now</span></div>' + (T.cam ? '<video id="thVideo" autoplay playsinline muted></video>' : '');
    if(T.msg) h += '<div class="' + T.msg.cls + '">' + esc(T.msg.text) + '</div>';
    var c = T.cur;
    if(c){
      var L = c.look || {};
      h += '<div class="box">' + (L.photo_url ? '<img src="' + esc(L.photo_url) + '" alt="">' : '') + '<div><b>' + esc(c.digits) + '</b>' +
        '<div>' + esc(L.title || (c.look ? 'Not found on barcodelookup.com: look at the box.' : 'Looking it up…')) + '</div>' +
        (c.known ? '<div class="n">Known now as ' + esc(c.known.item + ' ' + c.known.colour) + ', ' + c.known.pack + ' a box. Pick again to change it.</div>' : '') + '</div></div>';
      var ch = T.choices || {sizes: [], corners: [], finishes: []};
      function row(label, list, key, show){ return '<div class="lbl">' + label + '</div><div class="pick">' + list.map(function(v){
        return '<button class="plain' + (c[key] === v ? ' on' : '') + '" data-k="' + key + '" data-v="' + esc(v) + '">' + esc(show ? show(v) : v) + '</button>'; }).join('') + '</div>'; }
      h += row('Size', ch.sizes, 'size', function(v){ return v + '"'; }) + row('Corner', ch.corners, 'corner') + row('Finish', ch.finishes, 'finish') +
        '<div class="n">Aged Bronze doors get Matte Black hinges, so teach those boxes as Matte Black.</div>' +
        '<div class="lbl">Hinges In One Box</div><div class="pick"><input id="thPack" type="number" min="1" max="50" value="' + (c.pack || 2) + '" style="width:80px;font-size:15px;padding:6px">' +
        '<button class="save" id="thSave"' + (c.size && c.corner && c.finish ? '' : ' disabled') + '>Save This Hinge</button><button class="plain" id="thCancel">Cancel</button></div>';
    }
    var W = T.waiting.filter(function(w){ return !c || w.code !== c.code; });
    h += '<div class="lbl">Scanned On Orders, Not Known Yet (' + W.length + ')</div>' + (W.length ? '<table>' + W.map(function(w, i){
      return '<tr><td>' + (w.photo_url ? '<img src="' + esc(w.photo_url) + '" alt="">' : '') + '</td><td><b>' + esc(w.digits) + '</b>' + (w.hinge ? ' <span class="chip info">Hinge</span>' : '') +
        '<div class="n">' + esc(w.title || (w.found === false ? 'Not found on barcodelookup.com' : 'Not looked up yet')) + ' · scanned ' + w.times + (w.times === 1 ? ' time' : ' times') + '</div></td>' +
        '<td style="text-align:right"><button class="plain small" data-w="' + i + '">Teach</button></td></tr>'; }).join('') + '</table>' : '<div class="n">None.</div>');
    if(T.taught.length) h += '<details style="margin-top:10px"><summary class="lbl" style="cursor:pointer">Hinge Codes Taught (' + T.taught.length + ')</summary><table>' + T.taught.map(function(t, i){
      return '<tr><td>' + (t.photo_url ? '<img src="' + esc(t.photo_url) + '" alt="">' : '') + '</td><td><b>' + esc(t.item + ' · ' + t.colour) + '</b>, ' + t.pack + ' a box' +
        '<div class="n">' + esc(t.digits) + (t.title ? ' · ' + esc(t.title) : '') + ' · by ' + esc(t.by || '') + '</div></td>' +
        '<td style="text-align:right"><button class="plain small" data-t="' + i + '">Change</button></td></tr>'; }).join('') + '</table></details>';
    host.innerHTML = h; wire();
  }
  function wire(){
    $('thOpen').onclick = function(){ T.open = !T.open; if(!T.open) stopCam(); if(T.open) refresh(); draw(); };
    var b = $('thCam'); if(b) b.onclick = function(){ if(T.cam) stopCam(); else startCam(); draw(); };
    Array.prototype.forEach.call(host.querySelectorAll('[data-k]'), function(x){ x.onclick = function(){ T.cur[x.dataset.k] = x.dataset.v; keepPack(); draw(); }; });
    Array.prototype.forEach.call(host.querySelectorAll('[data-w]'), function(x){ x.onclick = function(){ var w = T.waiting.filter(function(w){ return !T.cur || w.code !== T.cur.code; })[+x.dataset.w];
      begin(w.code, w.digits, w.title || w.photo_url ? {found: true, title: w.title, photo_url: w.photo_url} : null); }; });
    Array.prototype.forEach.call(host.querySelectorAll('[data-t]'), function(x){ x.onclick = function(){ var t = T.taught[+x.dataset.t]; begin(t.code, t.digits, {found: true, title: t.title, photo_url: t.photo_url}); }; });
    var s = $('thSave'); if(s) s.onclick = save;
    var n = $('thCancel'); if(n) n.onclick = function(){ T.cur = null; T.msg = null; draw(); };
  }
  function keepPack(){ var p = $('thPack'); if(p && T.cur) T.cur.pack = Math.max(1, Math.min(50, parseInt(p.value, 10) || 2)); }
  function refresh(){
    return Promise.all([T.choices ? T.choices : rpc('hw_hinge_choices'), rpc('hw_teach_waiting'), rpc('hw_hinges_taught')])
      .then(function(r){ T.choices = r[0]; T.waiting = (r[1] || []).sort(function(a, b){ return (b.hinge ? 1 : 0) - (a.hinge ? 1 : 0); }); T.taught = r[2] || []; draw(); })
      .catch(function(e){ T.msg = {cls: 'bad', text: e.message}; draw(); });
  }
  function begin(code, digits, look){
    var known = T.taught.filter(function(t){ return t.code === code; })[0] || null;
    T.cur = {code: code, digits: digits, look: look, pack: known ? known.pack : 2, known: known};
    if(known){ var m = /^(.+)" Hinge · (.+)$/.exec(known.item) || []; T.cur.size = m[1]; T.cur.corner = m[2]; T.cur.finish = known.colour; }
    T.msg = null; T.open = true; draw();
    if(!look) GIDCAuth.api('/functions/v1/hw-code-lookup', {method: 'POST', body: JSON.stringify({code: digits})})
      .then(function(r){ return r.json(); }).catch(function(){ return {found: false}; })
      .then(function(l){ if(T.cur && T.cur.code === code){ T.cur.look = l || {found: false}; draw(); } });
  }
  function save(){
    keepPack(); var c = T.cur; $('thSave').disabled = true;
    rpc('hw_teach_hinge', {p_code: c.code, p_size: c.size, p_corner: c.corner, p_finish: c.finish, p_pack: c.pack}).then(function(r){
      beep(true); T.msg = {cls: 'ok', text: '✓ Saved: ' + c.digits + ' is ' + r.item + ' · ' + r.colour + ', ' + r.pack_qty + ' a box. Pick Hardware counts it by itself now.'};
      T.cur = null; return refresh();
    }).catch(function(e){ beep(false); T.msg = {cls: 'bad', text: e.message}; draw(); });
  }
  function scanned(raw){
    if(!T.open) return;
    var r = C.readCode(raw);
    if(!r.digits || !/^G:/.test(r.keys[0] || '')){ beep(false); T.msg = {cls: 'bad', text: 'That is not a product bar code (' + r.clean + '). Scan the bar code with the long number.'}; draw(); return; }
    beep(true); var w = T.waiting.filter(function(x){ return x.code === r.keys[0]; })[0];
    begin(r.keys[0], r.digits, w && (w.title || w.photo_url) ? {found: true, title: w.title, photo_url: w.photo_url} : null);
  }

  /* hand scanner: fast keys then Enter, while the card is open and no box is being typed in */
  var buf = '', t0 = 0, tLast = 0, idle = null;
  function inField(e){ var x = e.target; return x && (x.tagName === 'INPUT' || x.tagName === 'SELECT' || x.tagName === 'TEXTAREA'); }
  function finish(byEnter){ clearTimeout(idle); var s = buf, ms = tLast - t0; buf = ''; if(!s) return;
    var fast = s.length > 1 && ms / (s.length - 1) < 45; if(!byEnter && !(fast && s.length >= 6)) return; if(fast) scanned(s); }
  document.addEventListener('keydown', function(e){
    if(!T.open || inField(e)) return;
    if(e.key === 'Enter' || e.key === 'Tab'){ if(buf){ e.preventDefault(); finish(true); } return; }
    if(e.key && e.key.length === 1 && !e.ctrlKey && !e.metaKey && !e.altKey){
      var now = performance.now(); if(!buf || now - tLast > 300){ buf = ''; t0 = now; }
      buf += e.key; tLast = now; clearTimeout(idle); idle = setTimeout(function(){ finish(false); }, 150);
    }
  });

  /* phone or iPad camera: the same readers as Pick Hardware */
  var last = {text: '', at: 0};
  function hit(text){ var now = Date.now(); if(text === last.text && now - last.at < 4000){ last.at = now; return; } last = {text: text, at: now}; scanned(text); }
  function stopCam(){ var c = T.cam; T.cam = null; if(!c) return; c.stop = true; if(c.stream) c.stream.getTracks().forEach(function(t){ t.stop(); }); }
  function startCam(){
    if(!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia){ T.msg = {cls: 'bad', text: 'This browser has no camera access.'}; return; }
    var c = T.cam = {stop: false};
    var native = 'BarcodeDetector' in window ? BarcodeDetector.getSupportedFormats().then(function(f){ return f.indexOf('upc_a') >= 0 ? f : null; }).catch(function(){ return null; }) : Promise.resolve(null);
    native.then(function(fmts){
      return navigator.mediaDevices.getUserMedia({audio: false, video: {facingMode: {ideal: 'environment'}, width: {ideal: 1920}, height: {ideal: 1080}}}).then(function(stream){
        if(c.stop){ stream.getTracks().forEach(function(t){ t.stop(); }); return; }
        c.stream = stream; draw();
        var canvas = document.createElement('canvas'), g = canvas.getContext('2d', {willReadFrequently: true}), Z = window.ZXing, reader = null, det = null;
        if(fmts) det = new BarcodeDetector({formats: ['upc_a','upc_e','ean_13','ean_8','itf'].filter(function(f){ return fmts.indexOf(f) >= 0; })});
        else { var hints = new Map(); hints.set(Z.DecodeHintType.TRY_HARDER, true); reader = new Z.MultiFormatReader(); reader.setHints(hints); }
        (function loop(){
          if(c.stop) return; var v = $('thVideo');
          if(v && v.srcObject !== c.stream) v.srcObject = c.stream;
          if(!v || v.readyState < 2 || !v.videoWidth){ setTimeout(loop, 150); return; }
          if(det){ det.detect(v).then(function(cs){ if(cs && cs.length) hit(cs[0].rawValue); }).catch(function(){}).then(function(){ setTimeout(loop, 120); }); return; }
          var w = v.videoWidth, h = v.videoHeight, sc = Math.min(1, 1280 / Math.max(w, h));
          canvas.width = Math.round(w * sc); canvas.height = Math.round(h * sc); g.drawImage(v, 0, 0, canvas.width, canvas.height);
          try { hit(reader.decodeWithState(new Z.BinaryBitmap(new Z.HybridBinarizer(new Z.HTMLCanvasElementLuminanceSource(canvas)))).getText()); } catch(e) {}
          reader.reset(); setTimeout(loop, 100);
        })();
      });
    }).catch(function(e){ stopCam(); T.msg = {cls: 'bad', text: 'The camera could not start' + (e && e.name === 'NotAllowedError' ? ': camera permission was refused.' : '.')}; draw(); });
  }
  document.addEventListener('visibilitychange', function(){ if(document.hidden && T.cam){ stopCam(); draw(); } });

  /* only people who may pick hardware get the card */
  GIDCAuth.whoami().then(function(me){
    if(!me) return;
    return rpc('hw_hinge_choices').then(function(ch){ if(!ch) return; T.choices = ch; draw(); return refresh(); });
  }).catch(function(){ /* not allowed: no card */ host.remove(); });
  draw();
})();
