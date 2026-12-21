/* GIDC SIGN IN START: copied from shared/gidc-signin.js by scripts/port-signin.js. Do not edit here. */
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
/* GIDC SIGN IN END */
/* GIDC tools sign in.
   Same Supabase accounts as the measurement app. Everything on this site is one
   origin, so signing in on the landing page unlocks every tool beside it.

   Be clear-eyed about what this is: these are static pages with no server, so
   the gate keeps the tools tidy and out of casual reach. It is not a lock.
   Cloudflare Access is what actually refuses to serve the page. */
(function(){
  var CONFIG = {
    supabaseUrl: 'https://baakegbtuygtldksmant.supabase.co',
    supabaseAnonKey: 'sb_publishable_CSwwslH9Jt60-WK2fEJORw_k-R9n8Vj'
  };
  var SESSION = 'gidc:session';          // same key the measurement app uses
  var session = null;

  function load(){ try{ var v=localStorage.getItem(SESSION); session=v?JSON.parse(v):null; }
                   catch(e){ session=null; } return session; }
  function save(s){ session=s; try{ s?localStorage.setItem(SESSION,JSON.stringify(s))
                                     :localStorage.removeItem(SESSION); }catch(e){} }

  GIDCSignin.init({url: CONFIG.supabaseUrl, key: CONFIG.supabaseAnonKey,
    get: function(){ return session; },
    /* the role last seen is kept for the offline path in whoami */
    set: function(s){ if(s && session && session.role && s.user && session.user && s.user.id === session.user.id) s.role = session.role; save(s); }});

  /* Tools 3.41, Andrew 20 Dec: shop employees with no email address sign
     in with a sign in name. Their login is stored as name@shop.gidc.ca (an
     address nothing is ever sent to), so a name with no @ gets that ending. */
  function signIn(email, password){ return GIDCSignin.password(email, password); }
  function refresh(){
    if(!session || !session.refresh_token) return Promise.resolve(false);
    return GIDCSignin.renew();
  }
  /* Ask the database who this is. A token that no longer works is thrown away,
     so a stale session cannot leave someone looking signed in but broken. */
  /* What is asked for, newest shape first. Each column arrived with a SQL
     file, and asking for one that is not there yet is a 400, which would lock
     the whole team out of the site over a column, so the ask drops back one
     step at a time to what has always been there.
       dealer_role         two-sided-access.sql
       email_verified_at   email-verification.sql
       active              the installer roles
       measure_tech        final-measure.sql (the Measure Tech tick, 10 Dec) */
  var ASK = ['id,name,role,dealer_role,active,email_verified_at,measure_tech',
             'id,name,role,dealer_role,active,email_verified_at',
             'id,name,role,dealer_role,active', 'id,name,role,active', 'id,name,role'];
  function whoami(step){
    if(!session || !session.user) return Promise.resolve(null);
    step = step || 0;
    var cols = ASK[step];
    var url = CONFIG.supabaseUrl+'/rest/v1/profiles?select='+cols+'&id=eq.'+session.user.id;
    var hdr = {apikey:CONFIG.supabaseAnonKey, Authorization:'Bearer '+session.access_token};
    return fetch(url,{headers:hdr}).then(function(r){
      if(r.status===401) return refresh().then(function(ok){ return ok ? whoami(step) : null; });
      if(!r.ok) return step + 1 < ASK.length ? whoami(step + 1) : null;
      return r.json().then(function(rows){
        /* No profile row used to mean a sales representative, so any login at
           all became one. A login with no profile is now nobody, and isStaff
           below turns it away. */
        var me = rows.length ? rows[0]
               : {id: session.user.id, name: session.user.email, role:null};
        /* Someone stood down keeps their login and their history but stops
           getting in. Treated as no role at all, so every check below refuses
           without any of them needing to know about it. */
        if(me.active === false){ me.role = null; me.dealer_role = null; }
        /* Remember the role, so the offline path below has a real one to go on
           rather than inventing a generous default. */
        if(session){ session.role = me.role; save(session); }
        return me; });
    }).catch(function(){
      // offline: go on the role last seen, rather than locking someone out of
      // a tool that needs no connection anyway. No role ever seen, no entry.
      return session.user
        ? {id: session.user.id, name: session.user.email, role: session.role || null, offline:true}
        : null;
    });
  }

  /* ---- confirming an email address ----
     A login whose address has not been proven gets a banner on every page,
     with a button that emails them the link again. Before
     email-verification.sql has run there is no such field, so no banner.
     Once Andrew turns the switch on, the database shows an unconfirmed
     login nothing at all, and the banner says so plainly, because an empty
     page with no reason is the worst thing to be shown. */
  function verifyBanner(me){
    if(!me || me.offline || !('email_verified_at' in me) || me.email_verified_at) return;
    if(document.getElementById('gidc-verify')) return;
    var b = document.createElement('div');
    b.id = 'gidc-verify';
    b.style.cssText = 'position:sticky;top:0;z-index:2147483646;display:flex;flex-wrap:wrap;' +
      'gap:10px;align-items:center;padding:10px 16px;background:#FBF1E7;color:#9A4A12;' +
      'border-bottom:1px solid #EBD3BC;font:14px/1.4 -apple-system,BlinkMacSystemFont,' +
      '"Segoe UI",Roboto,Helvetica,Arial,sans-serif';
    function draw(required, said){
      b.innerHTML = '<span style="flex:1;min-width:240px"><b>Please confirm your email address.</b> ' +
        (required ? 'Until you do, nothing will load for you. '
                  : 'It takes one press of a button in an email we send you. ') +
        (said ? '<b>' + said + '</b>' : '') + '</span>' +
        '<button id="gidc-verify-go" style="font:inherit;font-weight:600;padding:6px 12px;' +
        'border-radius:8px;border:1px solid #9A4A12;background:#fff;color:#9A4A12;cursor:pointer">' +
        'Email me the link</button>';
      document.getElementById('gidc-verify-go').onclick = function(){
        this.disabled = true; this.textContent = 'Sending';
        api('/functions/v1/account-link', {method:'POST', headers:headers(true),
                                           body: JSON.stringify({action:'resend'})})
          .then(function(r){ return r.json().catch(function(){ return {}; }); })
          .then(function(j){ draw(required, String(j.said || j.error || 'Sent.')
            .replace(/[&<>"]/g, function(c){ return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]; })); })
          .catch(function(){ draw(required, 'Could not send it. Try again in a minute.'); });
      };
    }
    document.body.insertBefore(b, document.body.firstChild);
    draw(false, '');
    api('/rest/v1/app_settings?select=value&key=eq.require_verified_email', {headers:headers()})
      .then(function(r){ return r.ok ? r.json() : []; })
      .then(function(rows){ if(rows.length && rows[0].value === 'true') draw(true, ''); })
      .catch(function(){});
  }

  /* ---- who this site is for ----
     The tools site, the measurement app and the dealer portal all sign in
     against the same Supabase project: one set of logins, four front ends.
     So a dealer's login is a real login here, and that was all this gate
     ever asked for, which let a dealer reach every tool, the wholesale price
     list among them.

     Every list below is the roles that ARE allowed, never the ones that are
     not, so a role invented later cannot wander in because nobody remembered
     to exclude it. The same rule is written again in the database, which is
     what actually refuses; these lists only decide what a page shows.

     admin          everything
     user           Grinyer staff not yet put in a group
     sales          the showroom and the road
     manufacturing  the shop
     installer      on site, and nothing else: the go back form only
     sanding        the sanders (Tools 3.48, Andrew 20 Dec): the Initial Sand
                    and Final Sand tabs of Finishing and the Sanding Supplies
                    list, nothing else
     painting       the painter (Tools 3.50, Andrew 20 Dec): Finishing (every
                    tab), all of Order Supplies, Door Inventory and the Company
                    Dashboard, nothing else */
  var STAFF = ['admin', 'user', 'sales', 'manufacturing'];
  function roleOf(me){ return me ? String(me.role || '') : ''; }
  function isStaff(me){ return STAFF.indexOf(roleOf(me)) !== -1; }
  function isInstaller(me){ return roleOf(me) === 'installer'; }
  function isSanding(me){ return roleOf(me) === 'sanding'; }
  function isPainting(me){ return roleOf(me) === 'painting'; }
  /* Signs in to this site at all: the staff, and the roles that see only a
     few tiles of their own. */
  function worksHere(me){ return isStaff(me) || isInstaller(me) || isSanding(me) || isPainting(me) || roleOf(me) === 'tv'; }

  /* Who may open a given tool. A tool says which roles it is for, as a list
     or as one of the words below, and anything that says nothing is staff
     only, so a tool added later is closed until somebody opens it rather
     than open until somebody closes it. */
  var GROUPS = {
    staff:     STAFF,
    team:      STAFF.concat(['installer']),   // everyone who works here
    board:     STAFF.concat(['installer', 'tv']),   // the production board, and all a TV login gets
    admin:     ['admin'],
    shop:      ['admin', 'manufacturing', 'painting'],   // Order Supplies and Paint
    sales:     ['admin', 'sales'],
    installer: ['admin', 'installer']
  };
  function mayOpen(me, who){
    /* A tile may also name its own rule, for access that is a tick rather
       than a team role (Final Measure: admins and the Measure Tech tick). */
    if(typeof who === 'function') return !!(me && me.active !== false && who(me));
    var allowed = typeof who === 'string' ? (GROUPS[who] || GROUPS.staff)
                : (who && who.length)     ? who
                : GROUPS.staff;
    return allowed.indexOf(roleOf(me)) !== -1;
  }

  /* Anything on this site that needs to talk to Supabase as the signed in
     person goes through here, so the key and the token live in one place. */
  function headers(json){
    var h = {apikey: CONFIG.supabaseAnonKey};
    if(session && session.access_token) h.Authorization = 'Bearer ' + session.access_token;
    if(json) h['Content-Type'] = 'application/json';
    return h;
  }
  function api(path, opts){
    opts = opts || {};
    opts.headers = opts.headers || headers(!!opts.body);
    return fetch(CONFIG.supabaseUrl + path, opts).then(function(r){
      if(r.status !== 401) return r;
      return refresh().then(function(ok){
        if(!ok) return r;
        /* Andrew, 19 November: "logged in as admin it says I do not have
           permission". A sign in lasts an hour; after that the first save
           is refused, the session is renewed, and the save is sent again.
           The second try used to go with fresh headers only, which dropped
           every header the page had added, among them Prefer:
           return=representation. The save went in, but nothing came back,
           and the page read nothing back as not allowed. Now only the
           sign in headers are renewed and the page's own are kept. */
        var fresh = headers(!!opts.body), keep = opts.headers || {};
        Object.keys(keep).forEach(function(k){
          if(k.toLowerCase() !== 'authorization' && k.toLowerCase() !== 'apikey') fresh[k] = keep[k];
        });
        opts.headers = fresh;
        return fetch(CONFIG.supabaseUrl + path, opts);
      });
    });
  }

  window.GIDCAuth = {
    load:load, save:save, signIn:signIn, whoami:whoami,
    isStaff:isStaff, isInstaller:isInstaller, isSanding:isSanding, isPainting:isPainting, worksHere:worksHere,
    mayOpen:mayOpen, GROUPS:GROUPS,
    verifyBanner:verifyBanner,
    /* Why somebody signed in is not let in, in words they can act on. */
    whyNot:function(me){
      return me && me.dealer_role ? window.GIDCAuth.NOT_STAFF
           : (me && me.role === 'dealer' || me && me.role === 'dealer_admin')
             ? window.GIDCAuth.NOT_STAFF          // before two-sided-access.sql
           : 'That login is not set up for this site. Ask an administrator.';
    },
    FORGOT_URL: 'https://dealers.gidc.ca/account',
    NOT_STAFF:
      'That login belongs to a dealer account, which is for the ordering ' +
      'portal at dealers.gidc.ca. This site is for the Grinyer team.',
    NOT_YOURS:
      'This tool is not one of yours. If you think it should be, ask an ' +
      'administrator.',
    headers:headers, api:api,
    signOut:function(){ save(null); },
    user:function(){ return session && session.user ? session.user : null; }
  };
})();
