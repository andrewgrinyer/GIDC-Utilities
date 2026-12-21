/* GIDC SIGN IN: Face ID, the administrator code, and signing in again.
   One copy lives here. scripts/port-signin.js puts it into the four sites
   between its markers, so every page has it offline too. Do not edit the
   copies.

   Face ID is a passkey. It belongs to gidc.ca, so one set up opens every
   site. It is offered on iPhones, and to administrators on their own
   computer (Windows Hello, or Touch ID on a Mac), so a lost phone does not
   lock them out. Never on an iPad: the shop ones are shared, and a passkey
   proves who may unlock the device, not who is holding it.

   Nothing here is the lock. The database refuses a login that still owes
   its code (sql/signin-security.sql) whatever page is asking. */
window.GIDCSignin = (function(){
  var C = null, busy = null, renewing = null;
  var KEY = 'gidc:session', OWN = 'gidc:face', LATER = 'gidc:face:later', CODELATER = 'gidc:code:later';
  function ls(k, v){ try{ if(v === undefined) return localStorage.getItem(k);
    v === null ? localStorage.removeItem(k) : localStorage.setItem(k, v); }catch(e){} return null; }
  function stored(){ try{ return JSON.parse(ls(KEY) || 'null'); }catch(e){ return null; } }
  function keep(j){ var s = {access_token:j.access_token, refresh_token:j.refresh_token, user:j.user}; C.set(s); return s; }

  /* ---- talking to Supabase ---- */
  function auth(method, path, body, token){
    var h = {apikey: C.key};
    if(body) h['Content-Type'] = 'application/json';
    if(token) h.Authorization = 'Bearer ' + token;
    return fetch(C.url + path, {method: method, headers: h, body: body ? JSON.stringify(body) : undefined, cache: 'no-store'})
      .then(function(r){ return r.json().catch(function(){ return {}; }).then(function(j){
        if(r.ok) return j;
        var e = new Error(j.error_description || j.msg || j.message || 'Could not sign in');
        e.status = r.status; e.code = j.error_code || j.code; throw e; }); });
  }
  /* what this sign in still owes, asked of the database. Before
     signin-security.sql is in there is no such question, so: nothing. */
  function owes(token){
    return auth('POST', '/rest/v1/rpc/gidc_signin_state', {}, token)
      .then(function(j){ return j || {}; })
      .catch(function(e){ if(e.status === 401) throw e; return {}; });
  }

  /* ---- passkeys ---- */
  function b2u(b){ var s = ''; new Uint8Array(b).forEach(function(x){ s += String.fromCharCode(x); });
    return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, ''); }
  function u2b(s){ s = String(s).replace(/-/g, '+').replace(/_/g, '/'); while(s.length % 4) s += '=';
    var t = atob(s), a = new Uint8Array(t.length); for(var i = 0; i < t.length; i++) a[i] = t.charCodeAt(i); return a.buffer; }
  function pack(c){
    var r = c.response, out = {}, ks = ['clientDataJSON', 'attestationObject', 'authenticatorData', 'signature', 'userHandle'];
    ks.forEach(function(k){ if(r[k]) out[k] = b2u(r[k]); });
    if(r.getTransports) try{ out.transports = r.getTransports(); }catch(e){}
    return {id: c.id, rawId: b2u(c.rawId), type: c.type, response: out,
            clientExtensionResults: c.getClientExtensionResults ? c.getClientExtensionResults() : {}};
  }
  var UA = navigator.userAgent, iphone = /iPhone/.test(UA);
  /* an iPad calls itself a Macintosh, but no Mac has a touch screen */
  var kind = iphone ? 'Face ID' : /Windows NT/.test(UA) ? 'Windows Hello'
           : /Macintosh/.test(UA) && !navigator.maxTouchPoints ? 'Touch ID' : '';
  var here = iphone ? 'phone' : 'computer';
  /* offering: whether to suggest it. Otherwise a computer shows the button
     only once it has been set up there. */
  function canFace(offering){
    if(!kind || (!iphone && !offering && !ls(OWN)) || !window.PublicKeyCredential || !navigator.credentials) return Promise.resolve(false);
    try{ return PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable().catch(function(){ return false; }); }
    catch(e){ return Promise.resolve(false); }
  }
  function said(e){
    if(e && e.name === 'NotAllowedError') return new Error(kind + ' was cancelled, or is not set up on this ' + here + ' yet. Use your password.');
    if(e && e.code === 'passkey_disabled') return new Error(kind + ' is not switched on yet. Use your password.');
    return e;
  }
  function face(){
    return auth('POST', '/auth/v1/passkeys/authentication/options', {}).then(function(o){
      var p = o.options; p.challenge = u2b(p.challenge); p.userVerification = 'required';
      (p.allowCredentials || []).forEach(function(c){ c.id = u2b(c.id); });
      return navigator.credentials.get({publicKey: p}).then(function(c){
        return auth('POST', '/auth/v1/passkeys/authentication/verify', {challenge_id: o.challenge_id, credential: pack(c)}); });
    }).then(function(j){ ls(OWN, '1'); return j; }).catch(function(e){ throw said(e); });
  }
  /* already there (a Mac shares the iPhone's through iCloud) counts as set up */
  function addFace(){
    var t = C.get().access_token;
    return auth('POST', '/auth/v1/passkeys/registration/options', {}, t).then(function(o){
      var p = o.options; p.challenge = u2b(p.challenge); p.user.id = u2b(p.user.id);
      (p.excludeCredentials || []).forEach(function(c){ c.id = u2b(c.id); });
      p.authenticatorSelection = Object.assign({}, p.authenticatorSelection,
        {userVerification: 'required', residentKey: 'required', authenticatorAttachment: 'platform'});
      return navigator.credentials.create({publicKey: p}).then(function(c){
        return auth('POST', '/auth/v1/passkeys/registration/verify', {challenge_id: o.challenge_id, credential: pack(c)}, t); });
    }).catch(function(e){ if(!e || e.name !== 'InvalidStateError') throw said(e); }).then(function(){ ls(OWN, '1'); });
  }

  /* ---- the sheet every question is asked on ---- */
  function esc(s){ return String(s == null ? '' : s).replace(/[&<>"]/g, function(c){ return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]; }); }
  var CSS = '#gidc-si{position:fixed;inset:0;z-index:2147483647;background:rgba(23,23,26,.55);display:grid;place-items:center;padding:16px;overflow:auto;' +
    'font:16px/1.45 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif;color:#17171A}' +
    '#gidc-si .c{background:#fff;border-radius:14px;padding:22px;width:100%;max-width:380px;box-sizing:border-box}' +
    '#gidc-si h2{font-size:20px;margin:0 0 6px}#gidc-si p{margin:0 0 14px;color:#55555C;font-size:15px}' +
    '#gidc-si label{display:block;font-size:14px;margin:0 0 4px}' +
    '#gidc-si input{width:100%;box-sizing:border-box;font:inherit;padding:11px;border:1px solid #B9B9C0;border-radius:9px;margin:0 0 12px;background:#fff;color:#17171A}' +
    '#gidc-si button,.gidc-face{width:100%;font:inherit;font-weight:600;padding:12px;border-radius:9px;border:1px solid #C80000;background:#C80000;color:#fff;cursor:pointer;margin:0 0 8px}' +
    '#gidc-si button.q,.gidc-face{background:#fff;color:#17171A;border-color:#B9B9C0}#gidc-si button:disabled{opacity:.6}' +
    '#gidc-si .e{color:#B00000;font-size:14px;min-height:20px;margin:0 0 6px}#gidc-si .k{font:600 15px/1.5 ui-monospace,Menlo,monospace;word-break:break-all;background:#F6F6F7;border-radius:9px;padding:10px;margin:0 0 12px}' +
    '#gidc-si a.b{display:block;text-align:center;font-weight:600;color:#C80000;margin:0 0 14px}#gidc-si img{display:block;margin:0 auto 12px;width:180px;height:180px}';
  function style(){ if(document.getElementById('gidc-si-css')) return; var s = document.createElement('style'); s.id = 'gidc-si-css'; s.textContent = CSS; document.head.appendChild(s); }
  /* html, then buttons {id: fn}. A fn returning a promise closes the sheet
     when it settles well and shows the reason when it does not. */
  function sheet(html, acts, first){
    style();
    return new Promise(function(ok, no){
      var el = document.createElement('div'); el.id = 'gidc-si'; el.setAttribute('role', 'dialog'); el.setAttribute('aria-modal', 'true');
      el.innerHTML = '<div class="c">' + html + '</div>';
      /* the page underneath listens for keys and taps of its own */
      ['click','keydown','keyup','input','change','pointerdown','paste'].forEach(function(t){ el.addEventListener(t, function(e){ e.stopPropagation(); }); });
      function shut(){ if(el.parentNode) el.parentNode.removeChild(el); }
      function run(id){
        var bs = el.querySelectorAll('button'), err = el.querySelector('.e');
        bs.forEach(function(b){ b.disabled = true; }); if(err) err.textContent = '';
        Promise.resolve().then(function(){ return acts[id](el); }).then(function(v){
          if(v === undefined){ bs.forEach(function(b){ b.disabled = false; }); return; }
          shut(); ok(v);
        }).catch(function(e){
          if(e && e.stop){ shut(); return no(e); }
          bs.forEach(function(b){ b.disabled = false; });
          if(err) err.textContent = (e && e.message) || 'That did not work. Try again.';
        });
      }
      Object.keys(acts).forEach(function(id){ var b = el.querySelector('#' + id); if(b) b.addEventListener('click', function(){ run(id); }); });
      el.addEventListener('keydown', function(e){ if(e.key === 'Enter' && e.target.tagName === 'INPUT' && first){ e.preventDefault(); run(first); } });
      document.body.appendChild(el);
      var i = el.querySelector('input:not([value]),input[value=""]') || el.querySelector('input'); if(i) try{ i.focus(); }catch(e){}
    });
  }
  function stop(msg){ var e = new Error(msg); e.stop = true; return e; }

  /* ---- the administrator's code ---- */
  function verified(token){
    return auth('GET', '/auth/v1/user', null, token).then(function(u){
      return (u.factors || []).filter(function(f){ return f.status === 'verified' && f.factor_type === 'totp'; }); });
  }
  function check(id, el, token){
    var code = el.querySelector('#gidc-code').value.replace(/\D/g, '');
    if(code.length !== 6) throw new Error('Type the six digits.');
    return auth('POST', '/auth/v1/factors/' + id + '/challenge', {}, token)
      .then(function(c){ return auth('POST', '/auth/v1/factors/' + id + '/verify', {challenge_id: c.id, code: code}, token); })
      .catch(function(e){ throw e.status === 422 || e.status === 400 ? new Error('That code did not match. Wait for the next one and try again.') : e; });
  }
  var BOX = '<label for="gidc-code">Six digit code</label><input id="gidc-code" inputmode="numeric" autocomplete="one-time-code" maxlength="7">' +
            '<div class="e" role="alert"></div>';
  function askCode(j){
    return verified(j.access_token).then(function(fs){
      if(!fs.length) throw new Error('This login has no code set up.');
      return sheet('<h2>Enter your code</h2><p>Open the Passwords app, or wherever you keep your Grinyer code, and type the six digits.</p>' + BOX +
        '<button id="go">Continue</button><button id="no" class="q">Cancel</button>',
        {go: function(el){ return check(fs[0].id, el, j.access_token); }, no: function(){ throw stop('The code is needed to sign in.'); }}, 'go'); });
  }
  function setUpCode(j, must){
    return auth('POST', '/auth/v1/factors', {factor_type: 'totp', issuer: 'Grinyer', friendly_name: 'Code ' + new Date().toISOString().slice(0, 19)}, j.access_token)
      .then(function(f){
        var qr = String(f.totp.qr_code || ''); if(qr.indexOf('data:') === 0) qr = qr.slice(qr.indexOf(',') + 1);
        if(qr.charAt(0) === '<') qr = 'data:image/svg+xml;utf8,' + encodeURIComponent(qr);
        return sheet('<h2>Protect your administrator login</h2><p>Your login can see and change everything, so it needs a six digit code as well as a password.</p>' +
          (iphone ? '<a class="b" href="' + esc(f.totp.uri) + '">1. Tap to save the code on this phone</a>'
                  : '<p>1. Scan this with your iPhone camera.</p><img alt="Code to scan" src="' + esc(qr) + '">') +
          '<p>Or type this key into your code app:</p><div class="k">' + esc(f.totp.secret) + '</div><p>2. Type the six digits it shows.</p>' + BOX +
          '<button id="go">Turn it on</button><button id="no" class="q">' + (must ? 'Cancel' : 'Not now') + '</button>',
          {go: function(el){ return check(f.id, el, j.access_token); },
           no: function(){ return auth('DELETE', '/auth/v1/factors/' + f.id, null, j.access_token).catch(function(){}).then(function(){
             if(must) throw stop('Administrators need a code to sign in.'); return false; }); }}, 'go'); });
  }

  /* From a password or a passkey to a sign in that is finished. */
  function finish(j){
    return owes(j.access_token).then(function(s){
      if(s.need === 'code') return askCode(j);
      if(s.need === 'setup') return setUpCode(j, true);
      return j; });
  }
  function done(j){ return finish(j).then(function(x){ if(!x.user) x.user = j.user; return keep(x); }); }
  function password(email, pw){
    email = String(email || '').trim().toLowerCase();
    if(email && email.indexOf('@') < 0) email += '@shop.gidc.ca';
    return auth('POST', '/auth/v1/token?grant_type=password', {email: email, password: pw}).catch(function(e){
      throw e.status === 400 ? new Error('Those details were not recognised') : e; });
  }

  /* ---- offers, once somebody is in ---- */
  function offers(){
    var s = C.get(); if(!s) return Promise.resolve();
    return owes(s.access_token).then(function(st){
      return (st.admin && !st.has_code && !st.need && Date.now() > Number(ls(CODELATER) || 0)
        ? setUpCode(s, false).then(function(j){ if(j) keep(Object.assign({user: s.user}, j)); else ls(CODELATER, String(Date.now() + 864e5)); }) : Promise.resolve())
        .then(function(){ return canFace(true); }).then(function(can){
          if(!can || (!iphone && !st.admin) || !st.face_ok || ls(OWN) || Date.now() < Number(ls(LATER) || 0)) return;
          return sheet('<h2>Use ' + kind + ' next time?</h2><p>' + (iphone ? 'Sign in to every Grinyer app by looking at your phone. Only do this on your own phone, never on a shared one.'
              : 'Sign in to every Grinyer app from this computer, even if you lose your phone. Only do this on a computer nobody else can unlock.') + '</p>' +
            '<div class="e" role="alert"></div><button id="go">Set up ' + kind + '</button><button id="no" class="q">Not now</button>',
            {go: function(){ return addFace().then(function(){ return true; }); },
             no: function(){ ls(LATER, String(Date.now() + 14 * 864e5)); return false; }}); }); })
      .catch(function(){ /* an offer never gets in the way */ });
  }

  /* ---- the sign in ran out ----
     The page stays as it is, with whatever was being typed, and the same
     person signs in over the top of it. Somebody else starts afresh. */
  function again(old, why){
    if(busy) return busy;
    var mail = (old && old.user && old.user.email) || '';
    var show = mail.replace(/@shop\.gidc\.ca$/, '');
    function same(j){ if(old && old.user && j.user && j.user.id !== old.user.id) throw new Error('That is a different login. Press Someone else.'); return done(j).then(function(){ return true; }); }
    busy = canFace().then(function(can){
      return sheet('<h2>Sign in again</h2><p>' + esc(why || 'You have been signed out. Your work on this page is still here.') + '</p>' +
        (can ? '<button id="fc" class="q">Sign in with ' + kind + '</button>' : '') +
        '<label for="gidc-u">Email or sign in name</label><input id="gidc-u" autocapitalize="none" autocorrect="off" autocomplete="username" value="' + esc(show) + '">' +
        '<label for="gidc-p">Password</label><input id="gidc-p" type="password" autocomplete="current-password"><div class="e" role="alert"></div>' +
        '<button id="go">Sign in</button><button id="no" class="q">Someone else</button>',
        {fc: function(){ return face().then(same); },
         go: function(el){ return password(el.querySelector('#gidc-u').value, el.querySelector('#gidc-p').value).then(same); },
         no: function(){ C.set(null); location.reload(); return false; }}, 'go'); })
      .catch(function(){ return false; }).then(function(v){ busy = null; return v; });
    return busy;
  }
  /* Called when the database says 401. True means try again. */
  function renew(){
    if(renewing) return renewing;
    renewing = (function(){
      var mine = C.get(); if(!mine || !mine.refresh_token) return Promise.resolve(false);
      var now = stored();     // another tab or tool may have renewed it already
      if(now && now.refresh_token && now.refresh_token !== mine.refresh_token && now.user && mine.user && now.user.id === mine.user.id){ C.set(now); return Promise.resolve(true); }
      return auth('POST', '/auth/v1/token?grant_type=refresh_token', {refresh_token: mine.refresh_token}).then(function(j){
        keep(j);
        return finish(j).then(function(x){ if(x !== j) keep(Object.assign({user: j.user}, x)); return true; })
          .catch(function(e){ return e && e.stop ? again(mine, e.message) : false; });
      }, function(e){
        if(!e.status || e.status >= 500 || e.status === 429 || navigator.onLine === false) return false;   // no signal is not signed out
        now = stored();
        if(now && now.refresh_token && now.refresh_token !== mine.refresh_token && now.user && mine.user && now.user.id === mine.user.id){ C.set(now); return true; }
        return again(mine);
      });
    })().then(function(v){ renewing = null; return v; }, function(){ renewing = null; return false; });
    return renewing;
  }

  /* A Face ID button above the first field of a sign in screen. */
  function button(before, then, fail){
    canFace().then(function(can){
      if(!can || !before || !before.parentNode || before.parentNode.querySelector('.gidc-face')) return;
      style(); var b = document.createElement('button'); b.type = 'button'; b.className = 'gidc-face'; b.textContent = 'Sign in with ' + kind;
      b.style.margin = '0 0 14px';
      b.addEventListener('click', function(e){ e.stopPropagation(); b.disabled = true;
        face().then(done).then(then).catch(function(x){ b.disabled = false; fail(x); }); });
      before.parentNode.insertBefore(b, before); });
  }
  return {init: function(c){ C = c; }, password: function(e, p){ return password(e, p).then(done); }, renew: renew, offers: offers, button: button, finish: finish};
})();
