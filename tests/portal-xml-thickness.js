// Dealer portal 2.48 (Andrew 21 Dec 2026, CLE Clark): a line ordered in a
// different thickness from the slab in the Proliner .xml is a hard stop. The
// order shows a red note naming the opening and Submit refuses; once the two
// match it submits. Fake Supabase, nothing leaves the machine.
//
//   node tests/portal-xml-thickness.js      (SHOTS=dir saves pictures)
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const ROOT = path.join(__dirname, '..');
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p.endsWith('/')) p += 'index.html';
  const f = path.join(ROOT, 'dealer-portal', p);
  if(!fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', 'text/html'); r.end(fs.readFileSync(f));
}).listen(8762);
const UUID = '7a1c2a10-3b4d-4e5f-8a9b-0c1d2e3f4a5c';
const form = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'sold-order-form.json'), 'utf8'));
form.rows[1].opening = '14'; form.rows[1].productType = '1.75 Thick'; form.rows[1].xmlThick = 1.375;
const ORDER = {id:UUID, dealer_id:'D2', order_ref:'Clark', customer_name:'CLE', status:'draft',
  customer_addr:'123 Main St', customer_city:'Elyria', door_count:3, panel_count:3, created_at:'2026-12-21T20:00:00Z',
  created_by_name:'Dealer', files:[], form};
const ME = {id:'d1', name:'Dealer', role:null, dealer_role:'dealer', dealer_id:'D2', active:true, email_verified_at:'2026-10-01'};
let fails = 0, patches = [];
const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 600))); if(!ok) fails++; };

(async () => {
  const b = await chromium.launch();
  const ctx = await b.newContext({viewport:{width:1400, height:950}});
  const page = await ctx.newPage();
  const errs = []; page.on('pageerror', e => errs.push(e.message));
  const dialogs = []; page.on('dialog', d => { dialogs.push(d.message()); d.accept(); });
  await ctx.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const req = route.request(), u = new URL(req.url()), m = req.method();
    const j = (x, s=200) => route.fulfill({status:s, contentType:'application/json', body:JSON.stringify(x)});
    if(u.pathname === '/rest/v1/profiles') return j([ME]);
    if(u.pathname === '/rest/v1/dealers') return j([{id:'D2', name:'Savs Services', slug:'cle', active:true}]);
    if(u.pathname === '/rest/v1/dealer_orders' && m === 'GET') return j([ORDER]);
    if(u.pathname === '/rest/v1/dealer_orders' && m === 'PATCH'){ patches.push(JSON.parse(req.postData() || '{}')); return j([ORDER]); }
    if(u.pathname === '/auth/v1/user') return j({id:ME.id});
    return j([]);
  });
  const sess = JSON.stringify({access_token:'x', refresh_token:'y', user:{id:ME.id, email:'d@cle.ca'}});
  await page.goto('http://localhost:8762/robots.txt');
  await page.evaluate(s => localStorage.setItem('gidc:session', s), sess);
  await page.goto('http://localhost:8762/');
  await page.waitForSelector('tr[data-open]', {timeout:8000});
  await page.click('tr[data-open="' + UUID + '"] td:nth-child(2)'); await page.waitForSelector('#app .cards');

  const body = await page.innerText('#app');
  check('red note names opening 14 and both thicknesses',
    /1 line is ordered in a different thickness from the slab in the Proliner/.test(body) &&
    /Opening 14.*ordered 1\.75" thick where the Proliner slab is 1\.375" thick/.test(body), body.slice(0, 1500));
  check('Proliner mismatch tab counts it', /Proliner mismatch \(1\)/.test(body), body.slice(0, 800));
  if(process.env.SHOTS) await page.screenshot({path: path.join(process.env.SHOTS, 'thickness-stop.png')});

  await page.click('[data-submit]'); await page.waitForTimeout(400);
  const toastText = await page.evaluate(() => (document.querySelector('.toast') || {}).innerText || document.body.innerText);
  check('Submit refuses with the opening named', /different thickness from the slab in the Proliner \(opening 14\)/.test(toastText), toastText.slice(-400));
  check('nothing was sent', !patches.some(p => p.status === 'under_review') && !dialogs.length, {patches, dialogs});

  // the dealer puts the order right: the stop clears
  await page.evaluate(() => { state.order.form.rows.find(r => r.opening === '14').productType = '1.375 Solid'; render(); });
  const body2 = await page.innerText('#app');
  check('note gone once they match', !/different thickness/.test(body2), body2.slice(0, 800));
  await page.click('[data-submit]'); await page.waitForTimeout(400);
  check('Submit goes on to the confirm once they match', dialogs.some(d => /Submit it to Grinyer/.test(d)), dialogs);

  check('no page errors', !errs.length, errs);
  await b.close(); srv.close(); process.exit(fails ? 1 : 0);
})();
