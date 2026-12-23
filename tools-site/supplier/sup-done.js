/* GIDC supplier tools: the confirming pop up (Andrew 22 Dec: "a nice popping window
   confirming the change ... like we did for the dealer portal"). Same look as the
   dealer portal's thank you screen. Shared by every supplier page (doors, handles,
   GDL): include this file and call
     GidcDone.show({head: 'Marked Shipped', ref: 'CLE RICKLES 27', sub: '...', note: '...',
                    warn: '...', kind: 'ok' | 'fail', btn: 'Done', logo: 'url.png', auto: 6000})
   Call it only after the save has come back from the database. It closes on the
   button, a tap outside, Escape, or by itself after `auto` ms (default 6 s; 0 = stays).
   The same file is copied to dealer-portal/supplier-done.js (tests check they match). */
(function (root) {
  'use strict';
  var CSS = '.gdone{position:fixed;inset:0;z-index:300;display:flex;align-items:center;justify-content:center;padding:20px;background:rgba(23,23,26,.55);opacity:0;transition:opacity .25s}' +
    '.gdone.show{opacity:1}' +
    '.gdone-card{background:#fff;border-radius:18px;max-width:480px;width:100%;padding:30px 28px 24px;text-align:center;box-shadow:0 18px 50px rgba(0,0,0,.25);border-top:6px solid #C80000;transform:translateY(12px) scale(.98);transition:transform .3s;font:15px/1.45 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif;color:#17171A}' +
    '.gdone.show .gdone-card{transform:none}' +
    '.gdone-card .lg{height:46px;width:auto;display:block;margin:0 auto 16px}' +
    '.gdone-tick{width:70px;height:70px;border-radius:50%;background:#E7F5EC;color:#1E7B3A;display:flex;align-items:center;justify-content:center;margin:0 auto 14px}' +
    '.gdone-tick.fail{background:#FCECEC;color:#C80000}.gdone-tick svg{width:38px;height:38px}' +
    '.gdone-tick path{stroke-dasharray:40;stroke-dashoffset:40;animation:gdoneTick .5s .2s ease-out forwards}@keyframes gdoneTick{to{stroke-dashoffset:0}}' +
    '.gdone-card h2{margin:0 0 6px;font-size:24px;letter-spacing:-.01em}.gdone-card p{margin:0 0 6px;color:#6E6E76}' +
    '.gdone-card .ref{display:inline-block;margin:8px 0 4px;padding:8px 14px;border-radius:9px;background:#F4F3F1;font-weight:700}' +
    '.gdone-card .warn{margin-top:10px;padding:9px 12px;border-radius:9px;background:#FFF6DB;color:#8A6100;font-size:13.5px}' +
    '.gdone-card button{margin-top:18px;min-width:200px;padding:10px 18px;border-radius:9px;border:0;background:#17171A;color:#fff;font:inherit;font-weight:700;cursor:pointer}' +
    '@media (prefers-reduced-motion:reduce){.gdone,.gdone-card{transition:none}.gdone-tick path{animation:none;stroke-dashoffset:0}}';
  var TICK = '<svg viewBox="0 0 40 40" fill="none" aria-hidden="true"><path d="M10 21l7 7 14-15" stroke="currentColor" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"/></svg>';
  var CROSS = '<svg viewBox="0 0 40 40" fill="none" aria-hidden="true"><path d="M12 12l16 16M28 12L12 28" stroke="currentColor" stroke-width="4" stroke-linecap="round"/></svg>';
  var el = null, timer = null;
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"]/g, function (c) { return {'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;'}[c]; }); }
  function hide() { if (!el) return; clearTimeout(timer); el.classList.remove('show'); var e = el; el = null; setTimeout(function () { if (e.parentNode) e.parentNode.removeChild(e); }, 250); }
  function show(x) {
    x = x || {};
    if (!document.getElementById('gdone-css')) { var st = document.createElement('style'); st.id = 'gdone-css'; st.textContent = CSS; document.head.appendChild(st); }
    hide();
    var fail = x.kind === 'fail';
    el = document.createElement('div'); el.className = 'gdone'; el.setAttribute('role', 'dialog'); el.setAttribute('aria-live', 'polite');
    el.innerHTML = '<div class="gdone-card">' + (x.logo ? '<img class="lg" src="' + esc(x.logo) + '" alt="Grinyer Interior Doors and Closets">' : '') +
      '<div class="gdone-tick' + (fail ? ' fail' : '') + '">' + (fail ? CROSS : TICK) + '</div>' +
      '<h2>' + esc(x.head || (fail ? 'Not Saved' : 'Saved')) + '</h2>' + (x.ref ? '<div class="ref">' + esc(x.ref) + '</div>' : '') +
      (x.sub ? '<p style="margin-top:10px">' + esc(x.sub) + '</p>' : '') + (x.note ? '<p>' + esc(x.note) + '</p>' : '') +
      (x.warn ? '<div class="warn">' + esc(x.warn) + '</div>' : '') + '<div><button type="button">' + esc(x.btn || 'Done') + '</button></div></div>';
    document.body.appendChild(el);
    el.addEventListener('click', function (e) { if (e.target === el || e.target.tagName === 'BUTTON') hide(); });
    requestAnimationFrame(function () { if (el) el.classList.add('show'); });
    var b = el.querySelector('button'); if (b) b.focus();
    var ms = x.auto == null ? 6000 : x.auto; if (ms) timer = setTimeout(hide, ms);
  }
  document.addEventListener('keydown', function (e) { if (e.key === 'Escape' && el) hide(); });
  root.GidcDone = { show: show, hide: hide };
})(typeof window !== 'undefined' ? window : this);
