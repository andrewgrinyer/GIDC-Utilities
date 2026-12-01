/* Grinyer Environmental: who may open these pages.

   Andrew, 1 December 2026: this section is for Andrew Grinyer, Ashley
   Grinyer and Kevin Good only. That is a list of people, not a role, so
   the usual guard.js (which goes by role) is not used here. The page asks
   the database, can_use_ge(), which reads the list in ge_access. The
   database refuses everybody else underneath this page as well, so this
   only decides what is shown.

   Field crews lose signal. A page that has already said yes once on this
   phone remembers that (in the sign in it already keeps, nothing about
   any form), so the forms still open and the photo export still works
   with no connection. Saving to the database needs a connection anyway. */
(function(){
  var css = document.createElement('style');
  css.textContent =
    '#ge-hold{position:fixed;inset:0;z-index:2147483647;background:#F3FAFE;' +
      'display:grid;place-items:center;font:15px/1.5 -apple-system,BlinkMacSystemFont,' +
      '"Segoe UI",Roboto,Helvetica,Arial,sans-serif;color:#557A93;text-align:center;padding:24px}' +
    '#ge-hold b{color:#0D2B45;font-size:17px}' +
    '#ge-hold form{width:min(340px,100%);text-align:left;background:#fff;border:1px solid #CDE9F7;' +
      'border-radius:14px;padding:22px;box-shadow:0 1px 2px rgba(0,40,80,.05)}' +
    '#ge-hold form img{display:block;width:100%;height:auto;margin:0 0 6px}' +
    '#ge-hold .band{height:5px;border-radius:3px;margin:0 0 16px;' +
      'background:linear-gradient(90deg,#74D9FA,#31CFFB 35%,#20AAED 65%,#0065D3)}' +
    '#ge-hold label{display:block;font-size:13px;margin:12px 0 5px}' +
    '#ge-hold input{width:100%;box-sizing:border-box;min-height:44px;padding:10px 12px;font:inherit;' +
      'border:1px solid #CDE9F7;border-radius:9px;color:#0D2B45}' +
    '#ge-hold button{width:100%;margin-top:18px;min-height:46px;border:0;border-radius:10px;cursor:pointer;' +
      'background:linear-gradient(135deg,#20AAED,#0065D3);color:#fff;font:600 15px/1 inherit}' +
    '#ge-hold .err{color:#C0392B;font-size:14px;margin-top:12px}' +
    '#ge-hold .small{font-size:13px;margin-top:12px}' +
    '#ge-hold a{color:#0065D3;font-weight:600}' +
    '#ge-bar{position:sticky;top:0;z-index:40;display:flex;align-items:center;gap:12px;' +
      'padding:7px 14px;background:linear-gradient(90deg,#20AAED,#0065D3);color:#E8F7FE;' +
      'font:13px/1.3 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif}' +
    '#ge-bar a{color:#fff;text-decoration:none;font-weight:600}' +
    '#ge-bar a:hover{text-decoration:underline}' +
    '#ge-bar .who{margin-left:auto}' +
    '#ge-bar .off{background:#74D9FA;color:#082338;border-radius:999px;padding:1px 8px;font-weight:700}';
  document.head.appendChild(css);

  function esc(s){ return String(s == null ? '' : s).replace(/[&<>"]/g, function(c){
    return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]; }); }

  var hold = document.createElement('div');
  hold.id = 'ge-hold';
  hold.innerHTML = '<div>Checking your sign in&hellip;</div>';

  function bar(me, links){
    var b = document.createElement('div');
    b.id = 'ge-bar';
    b.innerHTML = links + '<span class="who">' + (me.offline ? '<span class="off">No signal</span> ' : '') +
      esc(me.name) + '</span><a href="#" id="ge-signout">Sign out</a>';
    document.body.insertBefore(b, document.body.firstChild);
    document.getElementById('ge-signout').onclick = function(e){ e.preventDefault(); GIDCAuth.signOut(); location.reload(); };
  }

  function remember(yes){
    try{
      var s = GIDCAuth.load();
      if(s){ s.ge = !!yes; GIDCAuth.save(s); }
    }catch(e){}
  }
  function remembered(){
    try{ var s = GIDCAuth.load(); return !!(s && s.ge); }catch(e){ return false; }
  }

  /* true, false, or null when the answer could not be had (no signal). */
  function canUse(){
    return GIDCAuth.api('/rest/v1/rpc/can_use_ge', {method:'POST', headers:GIDCAuth.headers(true), body:'{}'})
      .then(function(r){
        if(r.status === 404) throw new Error('setup');
        if(!r.ok) return false;
        return r.json().then(function(v){ return v === true; });
      })
      .catch(function(e){ if(e && e.message === 'setup') throw e; return null; });
  }

  /* Andrew, 1 December: the way in is gidc.ca, so these pages sign in
     themselves rather than sending anybody to the tools page. Same
     accounts as the tools site and the measurement app. */
  function signInForm(){
    var logo = location.pathname.indexOf('/forms') >= 0 ? '../ge-logo.png' : './ge-logo.png';
    hold.innerHTML = '<form id="ge-si" autocomplete="on"><img src="' + logo + '" alt="Grinyer Environmental">' +
      '<div class="band"></div><b>Sign in</b>' +
      '<label for="ge-u">Email</label><input id="ge-u" type="email" autocapitalize="none" autocomplete="username">' +
      '<label for="ge-p">Password</label><input id="ge-p" type="password" autocomplete="current-password">' +
      '<button type="submit">Sign in</button><div class="err" id="ge-err"></div>' +
      '<div class="small"><a href="' + (GIDCAuth.FORGOT_URL || 'https://dealers.gidc.ca/account') + '">Forgotten your password?</a></div></form>';
    document.getElementById('ge-si').onsubmit = function(e){
      e.preventDefault();
      var btn = this.querySelector('button'), err = document.getElementById('ge-err');
      btn.disabled = true; btn.textContent = 'Signing in\u2026'; err.textContent = '';
      GIDCAuth.signIn(document.getElementById('ge-u').value.trim(), document.getElementById('ge-p').value)
        .then(function(){ location.reload(); })
        .catch(function(x){ btn.disabled = false; btn.textContent = 'Sign in';
          err.textContent = (x && x.message) || 'Could not sign in'; });
    };
  }

  var ready = new Promise(function(resolve){
    function start(){
      document.body.appendChild(hold);
      if(!window.GIDCAuth){ hold.innerHTML = '<div><b>Something is missing</b><p>The sign in script did not load. Reload the page.</p></div>'; return; }
      GIDCAuth.load();
      GIDCAuth.whoami().then(function(me){
        if(!me){ signInForm(); return; }
        var ask = me.offline ? Promise.resolve(null) : canUse();
        ask.then(function(yes){
          if(yes === null) yes = remembered() ? 'offline' : false;
          if(yes){
            if(yes === true) remember(true);
            else me.offline = true;
            hold.parentNode && hold.parentNode.removeChild(hold);
            bar(me, (window.GE_BAR_LINKS || '<a href="https://gidc.ca">&larr; gidc.ca</a>'));
            if(GIDCAuth.verifyBanner && !me.offline) GIDCAuth.verifyBanner(me);
            resolve(me);
            return;
          }
          remember(false);
          hold.innerHTML = '<div><b>Not one of yours</b>' +
            '<p>Grinyer Environmental is open to Andrew Grinyer, Ashley Grinyer and Kevin Good.</p>' +
            '<p><a href="#" id="ge-out">Sign in as somebody else</a></p></div>';
          document.getElementById('ge-out').onclick = function(e){ e.preventDefault(); GIDCAuth.signOut(); location.reload(); };
        }).catch(function(){
          hold.innerHTML = '<div><b>Not set up yet</b>' +
            '<p>Run ge-environmental.sql in the Supabase SQL editor, then reload this page.</p></div>';
        });
      });
    }
    if(document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start);
    else start();
  });

  function uid4(){
    if(window.crypto && crypto.randomUUID) return crypto.randomUUID();
    return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, function(c){
      var r = Math.random() * 16 | 0; return (c === 'x' ? r : (r & 0x3 | 0x8)).toString(16); });
  }
  /* Read rows, or throw with a sentence a person can act on. */
  function get(path){
    return GIDCAuth.api(path, {headers: GIDCAuth.headers()}).then(function(r){
      if(!r.ok) return r.text().then(function(t){ throw new Error(why(r.status, t)); });
      return r.json();
    });
  }
  function send(path, method, body, extra){
    var h = GIDCAuth.headers(true);
    if(extra) for(var k in extra) h[k] = extra[k];
    return GIDCAuth.api(path, {method: method, headers: h, body: body == null ? undefined : JSON.stringify(body)})
      .then(function(r){
        if(!r.ok) return r.text().then(function(t){ throw new Error(why(r.status, t)); });
        return r.status === 204 ? null : r.json().catch(function(){ return null; });
      });
  }
  function why(status, text){
    var msg = '';
    try{ var j = JSON.parse(text); msg = j.message || j.error || j.msg || ''; }catch(e){ msg = text || ''; }
    if(status === 404 && /relation|bucket|not found/i.test(msg)) return 'Not set up yet: run ge-environmental.sql in Supabase.';
    if(status === 401 || status === 403) return 'Not allowed. Sign in again on the tools page.' + (msg ? ' (' + msg + ')' : '');
    return msg || ('The database said ' + status);
  }
  function upload(bucket, path, blob, type){
    var h = GIDCAuth.headers();
    h['Content-Type'] = type || blob.type || 'application/octet-stream';
    return GIDCAuth.api('/storage/v1/object/' + bucket + '/' + encodeURI(path),
                        {method: 'POST', headers: h, body: blob})
      .then(function(r){
        if(!r.ok) return r.text().then(function(t){ throw new Error(why(r.status, t)); });
        return path;
      });
  }
  /* A link that works for ten minutes, for viewing or downloading. */
  function link(bucket, path, downloadAs){
    return send('/storage/v1/object/sign/' + bucket + '/' + encodeURI(path), 'POST', {expiresIn: 600})
      .then(function(j){
        var u = 'https://baakegbtuygtldksmant.supabase.co/storage/v1' + j.signedURL;
        if(downloadAs) u += (u.indexOf('?') < 0 ? '?' : '&') + 'download=' + encodeURIComponent(downloadAs);
        return u;
      });
  }
  function removeFile(bucket, path){
    return GIDCAuth.api('/storage/v1/object/' + bucket + '/' + encodeURI(path),
                        {method: 'DELETE', headers: GIDCAuth.headers()})
      .then(function(r){ if(!r.ok) return r.text().then(function(t){ throw new Error(why(r.status, t)); }); });
  }

  window.GE = {ready: ready, esc: esc, uid4: uid4, get: get, send: send,
               upload: upload, link: link, removeFile: removeFile};
})();
