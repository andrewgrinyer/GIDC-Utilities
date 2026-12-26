/* Dropped into each tool. Holds the page back until a session is present, then
   shows a slim bar saying who is signed in with a way back to the tools list. */
(function(){
  var css = document.createElement('style');
  css.textContent =
    '#gidc-hold{position:fixed;inset:0;z-index:2147483647;background:#F6F6F7;' +
      'display:grid;place-items:center;font:15px/1.5 -apple-system,BlinkMacSystemFont,' +
      '"Segoe UI",Roboto,Helvetica,Arial,sans-serif;color:#6E6E76;text-align:center;padding:24px}' +
    '#gidc-hold a{color:#C80000;font-weight:600}' +
    '#gidc-bar{position:sticky;top:0;z-index:2147483646;display:flex;align-items:center;gap:12px;' +
      'padding:7px 14px;background:#fff;border-bottom:1px solid #E2E2E6;' +
      'font:13px/1.3 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif;color:#6E6E76}' +
    '#gidc-bar a{color:#C80000;text-decoration:none;font-weight:600}' +
    '#gidc-bar a:hover{text-decoration:underline}' +
    '#gidc-bar .who{margin-left:auto}' +
    /* Andrew 23 Dec: a copyright line on every page. It sits in this bar,
       which every tool already has, so it takes no room from the work. */
    '#gidc-bar .cr{margin-left:auto;font-size:11px;color:#9A9AA2;white-space:nowrap}' +
    '#gidc-bar .cr .s,#gidc-bar .cr .m{display:none}' +
    /* Tools 3.111, Andrew 23 Dec: the confidential line sits beside the
       copyright, shorter as the screen gets narrower. */
    '@media (max-width:1100px){#gidc-bar .cr .l{display:none}#gidc-bar .cr .m{display:inline}}' +
    '@media (max-width:620px){#gidc-bar .cr .m{display:none}#gidc-bar .cr .s{display:inline}#gidc-bar .cr{font-size:10px}}';
  document.head.appendChild(css);

  var hold = document.createElement('div');
  hold.id = 'gidc-hold';
  hold.innerHTML = '<div>Checking your sign in…</div>';
  function showHold(){ if(!hold.parentNode) document.body.appendChild(hold); }
  function dropHold(){ if(hold.parentNode) hold.parentNode.removeChild(hold); }

  function bar(name){
    var b = document.createElement('div');
    b.id = 'gidc-bar';
    b.innerHTML = '<a href="/">← All tools</a>' +
      '<span class="cr"><span class="l">Confidential. For Authorized Grinyer Users Only. Use Is Recorded. ' +
      '© 2026 Andrew Grinyer. All Rights Reserved.</span>' +
      '<span class="m">Confidential. Authorized Grinyer Users Only. © 2026 Andrew Grinyer</span>' +
      '<span class="s">Confidential. © 2026 Andrew Grinyer</span></span>' +
      '<span class="who">' + String(name||'').replace(/[&<>"]/g, function(c){
        return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]; }) + '</span>';
    document.body.insertBefore(b, document.body.firstChild);
  }

  function start(){
    showHold();
    if(!window.GIDCAuth){ dropHold(); return; }   // gate missing: never block the tool
    GIDCAuth.load();
    GIDCAuth.whoami().then(function(me){
      /* Being a real login is not enough. Every one of these tools is the
         Grinyer team's, and one of them is the wholesale price list, so a
         dealer login is turned away here as well as on the tools page.

         Which group a tool is for is set by the page itself, as
         window.GIDC_TOOL = {who:'shop'} before this script runs. A page that
         says nothing is staff only, so a tool added later is closed until
         somebody opens it rather than the other way round. */
      var who = (window.GIDC_TOOL && window.GIDC_TOOL.who) || 'staff';
      if(GIDCAuth.mayOpen ? GIDCAuth.mayOpen(me, who)
                          : (GIDCAuth.isStaff ? GIDCAuth.isStaff(me) : !!me)){
        dropHold(); bar(me.name);
        if(GIDCAuth.verifyBanner) GIDCAuth.verifyBanner(me);
        return;
      }
      /* Signed in, works here, but this one is not theirs. Their session
         stays: they are not in the wrong building, just the wrong room. */
      if(GIDCAuth.worksHere ? GIDCAuth.worksHere(me)
                            : GIDCAuth.isStaff && (GIDCAuth.isStaff(me) || GIDCAuth.isInstaller(me))){
        hold.innerHTML = '<div><b style="color:#17171A;font-size:17px">Not one of yours</b>' +
          '<p>' + GIDCAuth.NOT_YOURS + '</p>' +
          '<p><a href="/">Back to your tools</a></p></div>';
        return;
      }
      /* A dealer is recorded in dealer_role since two-sided-access.sql, and
         in role before it. */
      if(me && (me.dealer_role || me.role)){
        GIDCAuth.signOut();
        hold.innerHTML = '<div><b style="color:#17171A;font-size:17px">Not this way</b>' +
          '<p>' + GIDCAuth.NOT_STAFF + '</p>' +
          '<p><a href="https://dealers.gidc.ca">Open the dealer portal</a></p></div>';
        return;
      }
      signInHere();
    });
  }

  /* Tools 3.122.1, Andrew 23 Dec: the shop TV browser has no working cursor, so
     "Go to the tools page" could not be pressed. Signed out, a tool now shows
     the sign in boxes itself, large, with the name box ready to type in. The
     remote's arrows move between the boxes and the button, and Enter (OK, or
     Next on the on screen keyboard) goes to the next one and then signs in.
     The session is kept like any other sign in, so the TV stays signed in. */
  function signInHere(){
    var big = 'display:block;width:100%;box-sizing:border-box;font:inherit;font-size:24px;' +
              'padding:14px 16px;margin:0 0 14px;border:2px solid #C9C9CF;border-radius:10px;background:#fff;color:#17171A';
    hold.innerHTML = '<form id="gidc-si" style="width:min(520px,90vw);font-size:22px;text-align:left" autocomplete="on">' +
      '<b style="display:block;color:#17171A;font-size:30px;margin-bottom:6px">Please sign in</b>' +
      '<p style="margin:0 0 18px">This tool is part of the GIDC tools site.</p>' +
      '<label for="gidc-si-u">Sign in name or email</label>' +
      '<input id="gidc-si-u" style="' + big + '" autocapitalize="none" autocorrect="off" spellcheck="false" ' +
        'autocomplete="username" enterkeyhint="next">' +
      '<label for="gidc-si-p">Password</label>' +
      '<input id="gidc-si-p" type="password" style="' + big + '" autocomplete="current-password" enterkeyhint="go">' +
      '<button id="gidc-si-go" type="submit" style="' + big + ';background:#C80000;border-color:#C80000;color:#fff;font-weight:700">Sign In</button>' +
      '<div id="gidc-si-err" style="color:#C80000;min-height:1.5em"></div>' +
      '<p style="margin:8px 0 0;font-size:16px"><a href="/">Go to the tools page</a></p></form>';
    var u = document.getElementById('gidc-si-u'), pw = document.getElementById('gidc-si-p'),
        go = document.getElementById('gidc-si-go'), err = document.getElementById('gidc-si-err'),
        order = [u, pw, go];
    var ring = document.createElement('style');
    ring.textContent = '#gidc-si input:focus,#gidc-si button:focus{outline:4px solid #1A73E8;outline-offset:2px}';
    hold.appendChild(ring);
    function move(el, by){ var i = order.indexOf(el) + by; if(i >= 0 && i < order.length) order[i].focus(); }
    order.forEach(function(el){
      el.addEventListener('keydown', function(e){
        var k = e.key || '';
        if(k === 'ArrowDown'){ e.preventDefault(); move(el, 1); }
        else if(k === 'ArrowUp'){ e.preventDefault(); move(el, -1); }
        else if(k === 'Enter' && el !== go && !(el === pw && u.value.trim() && pw.value)){
          e.preventDefault(); if(el === u && !u.value.trim()) return; move(el, 1);
        }
      });
    });
    document.getElementById('gidc-si').addEventListener('submit', function(e){
      e.preventDefault();
      if(!u.value.trim()){ u.focus(); return; }
      if(!pw.value){ pw.focus(); return; }
      go.disabled = true; go.textContent = 'Signing in…'; err.textContent = '';
      GIDCAuth.signIn(u.value, pw.value).then(function(){ location.reload(); })
        .catch(function(x){
          go.disabled = false; go.textContent = 'Sign In';
          err.textContent = (x && x.message) || 'Could not sign in'; pw.value = ''; pw.focus();
        });
    });
    setTimeout(function(){ u.focus(); }, 50);
  }
  if(document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start);
  else start();
})();
