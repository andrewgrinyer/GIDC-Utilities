/* GIDC Final Measure. The page is fetched network first, so a new build is
   seen at once; the saved copy only answers when there is no signal, so the
   app still opens in a basement. Nothing that is not a success is stored.
   Supabase is never cached. */
const CACHE = 'fm-1.33';  // 1.33 Final Measurement Report PDF saved to the order folder (Andrew 25 Dec). 1.32 draft drawings from the sent PRLD, shown on the job (Andrew 24 Dec). 1.31.3 confidential line above the copyright (Andrew 23 Dec). 1.31.2 copyright line under the version (Andrew 23 Dec). 1.31.1 handle height on double swing doors into the Proliner file LockPos (Andrew 22 Dec). 1.31 paint sign off by email, the colour chosen goes onto the order (Andrew 20 Dec). 1.30 one release: door link from the portal (#order=&door=), Add Pine GDL only, floor strip bump stop note, bypass drawing full size. 1.29.2 no Add Pine on interior bypass (Access ticks it). 1.29.1 door thickness on swing doors (Andrew 19 Dec). 1.29 change orders (colour and hardware changes signed for, sent to the office), Andrew 19 Dec; 1.28.4 double swing width is each door's on the portal row (Andrew 19 Dec). 1.28.3 scripts fetched fresh (?v= and network first), Andrew's iPad kept an old prld-convert.js (19 Dec). 1.28.2 size note goes when the slab matches the estimate; 1.28.1 PRLD on older iPad Safari (fflate.js), Andrew 19 Dec
const SHELL = ['./', './index.html', './manifest.webmanifest', './icon-192.png', './icon-512.png', './apple-touch-icon.png', './fflate.js?v=1.31.1', './prld-codec.js?v=1.31.1', './prld-templates.js?v=1.31.1', './prld-convert.js?v=1.31.1', './pdf-lib-1.17.1.min.js?v=1.33', './job-report-pdf.js?v=1.33'];
const keepable = r => !!r && r.ok && r.type !== 'opaque';
self.addEventListener('install', e => e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL)).then(() => self.skipWaiting())));
self.addEventListener('activate', e => e.waitUntil(caches.keys()
  .then(k => Promise.all(k.filter(x => x !== CACHE).map(x => caches.delete(x)))).then(() => self.clients.claim())));
function store(req, res){ if(!keepable(res)) return res; const copy = res.clone(); caches.open(CACHE).then(c => c.put(req, copy)); return res; }
self.addEventListener('fetch', e => {
  const req = e.request; if(req.method !== 'GET') return;
  const url = new URL(req.url); if(url.origin !== location.origin) return;
  const isPage = req.mode === 'navigate' || url.pathname.endsWith('.html') || url.pathname === '/' || url.pathname.endsWith('.js');   // 1.28.3: scripts network first too
  if(isPage){ e.respondWith(fetch(req).then(res => store(req, res))
    .catch(() => caches.match(req).then(r => (keepable(r) ? r : null) || caches.match('./index.html')))); return; }
  e.respondWith(caches.match(req).then(r => (keepable(r) ? r : null) || fetch(req).then(res => store(req, res))));
});
