/* Cache name carries the build, so deploying a new one clears the old cache.
   The page itself is fetched network-first: a stale build is worse than a slow
   one, and we have already been bitten by that.

   Nothing that is not a success is ever stored. An earlier version of this
   file cached whatever came back, so a single 403 from the edge could be kept
   and handed out afterwards, which is exactly what happened on 23 Sep 2026.
   A response already in the cache from that version is ignored and refetched. */
const CACHE = 'gidc-17.8';  // 2.99.30 swing door in a rough opening at least 1 1/2" under it both ways, bigger door recommended at 4" or more (Andrew 24 Dec); 2.99.29 AI picture line on Before and After, estimate terms wording (Andrew 23 Dec); 2.99.28 optional photo permission tick above the order signature, saved with the signature (Andrew 23 Dec); 2.99.27 copyright line on the job list and sign in screen (Andrew 23 Dec); 2.99.26 22" x 6'8" mirror doors are special order, S/O (Andrew 21 Dec); 2.99.25 QuickBooks invoice kept at signing, real send, catch up (Andrew 21 Dec); 2.99.24 QuickBooks invoice reads the whole Hardware box (barn, pocket, pivot); 2.99.23 QuickBooks Invoice button on sold jobs (admin, Andrew 20 Dec); 2.99.22 GDL quantity to the portal is the doors in the set (Andrew 20 Dec); 2.99.21 change orders from Final Measure reviewed on the job (Andrew 19 Dec); 2.99.20 router and stop, mixed door picks, GDL frame and insert travel to the portal order; 2.99.19, middle door finger pulls travel to Final Measure and Cutting (Andrew 18 Dec)
const SHELL = ['./', './index.html', './hyperformula-3.0.1.min.js', './icon-192.png', './icon-512.png',
               './apple-touch-icon.png', './manifest.webmanifest',
               './handle-hardware-selection.pdf', './bypass-door-overlap-guide.pdf',
               './bifold-door-fit-guide.pdf', './handle-hardware-selection.png',
               './condo-installation-agreement.pdf', './condo-installation-agreement.png',
               './closet-installation-details-patch.pdf', './closet-installation-details-patch.png',
               './closet-installation-details-paint.pdf', './closet-installation-details-paint.png',
               './condo-closet-wall-spaces.pdf', './condo-closet-wall-spaces.png',
               './oversized-valance-build-down.pdf', './oversized-valance-build-down.png',
               './bypass-door-overlap-guide.png', './bifold-door-fit-guide.png',
               './pdf-lib-1.17.1.min.js', './pdfjs-3.11.174.min.js', './pdfjs-worker-3.11.174.min.js',
               './gidc-about-family.jpg', './gidc-about-factory.jpg', './gidc-about-template.jpg',
               './gidc-about-cnc.jpg', './gidc-about-cut-doors.jpg', './gidc-about-paint.jpg',
               './gidc-about-oven.jpg', './gidc-about-installed.jpg', './gidc-about-sanding.jpg',
               './1-lite-clear.jpg',
               './1-lite-double-sided-mirror.jpg',
               './1-lite-laundry.jpg',
               './1-lite-mirror.jpg',
               './1-lite-pantry.jpg',
               './1-lite-privacy-glass.jpg',
               './1-lite-rain.jpg',
               './1-lite-reed.jpg',
               './1-panel-shaker.jpg',
               './10-lite-clear.jpg',
               './15-lite-clear-glass.jpg',
               './2-panel-arch.jpg',
               './2-panel-raised.jpg',
               './2-panel-roman.jpg',
               './2-panel-shaker.jpg',
               './3-lite-clear-glass.jpg',
               './3-lite-privacy.jpg',
               './3-panel-equal-shaker.jpg',
               './3-panel-shaker.jpg',
               './4-lite-clear-glass.jpg',
               './4-lite-privacy-glass.jpg',
               './4-panel-shaker.jpg',
               './5-lite-clear-glass.jpg',
               './5-lite-privacy-glass.jpg',
               './5-panel-shaker.jpg',
               './aberdeen-beveled.jpg',
               './alki-modern.jpg',
               './ballard-modern.jpg',
               './benton-raised.jpg',
               './berkley.jpg',
               './birkdale-beveled.jpg',
               './bonneville-raised.jpg',
               './carrara-raised.jpg',
               './cheyenne-raised.jpg',
               './colonist-raised.jpg',
               './columbia-raised.jpg',
               './conmore-beveled.jpg',
               './craftsman-iii-beveled.jpg',
               './denman-modern.jpg',
               './fairview-modern.jpg',
               './flush-white.jpg',
               './gdl-awamori.jpg',
               './gdl-economy-glass.jpg',
               './gdl-glissade-bifold.jpg',
               './gdl-glissade-square.jpg',
               './gdl-glissade-swept.jpg',
               './glissade-style-1.jpg',
               './glissade-style-2.jpg',
               './glissade-style-3.jpg',
               './glissade-style-4.jpg',
               './glissade-style-5.jpg',
               './glissade-style-6.jpg',
               './glissade-style-7.jpg',
               './glissade-style-8.jpg',
               './glissade-style-9.jpg',
               './glissade-bifold-style-1.jpg',
               './glissade-bifold-style-2.jpg',
               './glissade-bifold-style-3.jpg',
               './glissade-bifold-style-4.jpg',
               './glissade-bifold-style-5.jpg',
               './glissade-bifold-style-6.jpg',
               './glissade-bifold-style-7.jpg',
               './glissade-bifold-style-8.jpg',
               './glissade-bifold-style-9.jpg',
               './gdl-malai.jpg',
               './gdl-midori.jpg',
               './gdl-select.jpg',
               './gdl-soba.jpg',
               './granville-modern.jpg',
               './kingston-raised.jpg',
               './laurelhurst-modern.jpg',
               './lincoln-park.jpg',
               './livingston.jpg',
               './logan.jpg',
               './lopez-raised.jpg',
               './madison-beveled.jpg',
               './melrose.jpg',
               './mercer-beveled.jpg',
               './monroe-beveled.jpg',
               './montlake-modern.jpg',
               './plantation-louver.jpg',
               './ravenna-modern.jpg',
               './riverside.jpg',
               './robson-modern.jpg',
               './rockport-raised.jpg',
               './rosario-raised.jpg',
               './santa-fe-raised.jpg',
               './vanair-ventilated.jpg',
               './whitman-beveled.jpg',
               './winslow.jpg',
               './winthrop-beveled.jpg',
               './yarrow-beveled.jpg'];

const keepable = res => res && res.ok && res.status === 200 && res.type !== 'opaque';

self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', e => {
  e.waitUntil(caches.keys()
    .then(keys => Promise.all(keys.filter(k => k !== CACHE).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});

function store(req, res){
  if(!keepable(res)) return res;                         // never keep an error
  const copy = res.clone();
  caches.open(CACHE).then(c => c.put(req, copy));
  return res;
}

self.addEventListener('fetch', e => {
  const req = e.request;
  if(req.method !== 'GET') return;                       // never cache writes
  const url = new URL(req.url);
  if(url.origin !== location.origin) return;             // Supabase always goes to the network

  const isPage = req.mode === 'navigate' || url.pathname.endsWith('.html') ||
                 url.pathname === '/' || url.pathname === '';
  if(isPage){
    e.respondWith(
      fetch(req).then(res => store(req, res))
        .catch(() => caches.match(req).then(r =>
          (keepable(r) ? r : null) || caches.match('./index.html')))
    );
    return;
  }
  e.respondWith(caches.match(req).then(r =>
    (keepable(r) ? r : null) || fetch(req).then(res => store(req, res))));
});
