// Dealer portal 2.28, Andrew 10 Dec: a login with the Measure Tech tick and
// no team access signs in to the portal on Grinyer's side (Grinyer orders
// only; the database's my_dealer() decides which orders come back, tested in
// sql/tests/sold-to-portal.sh). Fake Supabase, nothing leaves.
//
//   node tests/portal-measure-tech.js
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const ROOT = path.join(__dirname, '..');
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p.endsWith('/')) p += 'index.html';
  const f = path.join(ROOT, 'dealer-portal', p);
  if(!fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', 'text/html'); r.end(fs.readFileSync(f));
}).listen(8741);
const form = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'sold-order-form.json'), 'utf8'));
const ORDERS = [{id:'m1', dealer_id:'G1', order_ref:'Mary Smith', customer_name:'GRINYER', status:'draft',
  customer_addr:'12 Elm St', customer_city:'Barrie', paint_colour:'Extra White', door_count:3, panel_count:3,
  created_at:'2026-12-09T20:00:00Z', created_by_name:'Measurement app', access_order_id:9001, access_order_no:'8999',
  files:[], form}];
let fails = 0;
const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 600))); if(!ok) fails++; };
(async () => {
  const b = await chromium.launch();
  const page = await b.newPage(); await page.setViewportSize({width:1400, height:950});
  const errs = []; page.on('pageerror', e => errs.push(e.message)); page.on('dialog', d => d.accept());
  const ME = {id:'t1', name:'Kevin Tech', role:null, dealer_role:null, dealer_id:null, measure_tech:true, active:true, email_verified_at:'2026-10-01'};
  await page.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const req = route.request(), u = new URL(req.url()), m = req.method();
    const j = (x, s=200) => route.fulfill({status:s, contentType:'application/json', body:JSON.stringify(x)});
    if(u.pathname === '/rest/v1/profiles') return j([ME]);
    if(u.pathname === '/rest/v1/dealers') return j([{id:'G1', name:'Grinyer', slug:'GRINYER', active:true}]);
    if(u.pathname === '/rest/v1/dealer_orders' && m === 'GET'){
      const id = (u.searchParams.get('id') || '').replace(/^eq\./, '');
      return j(id ? ORDERS.filter(o => o.id === id) : ORDERS);
    }
    if(u.pathname === '/auth/v1/user') return j({id:ME.id});
    return j([]);
  });
  await page.goto('http://localhost:8741/');
  await page.evaluate(id => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id, email:'o@gidc.ca'}})), ME.id);
  await page.goto('http://localhost:8741/');
  await page.waitForSelector('tr[data-open]', {timeout:8000}).catch(async e => {
    console.log('PAGE:', (await page.innerText('body')).slice(0, 800), errs); throw e; });
  await page.click('tr[data-open="m1"] td:nth-child(2)'); await page.waitForSelector('#app .cards');
  const got = await page.evaluate(() => ({
    note: (document.querySelector('#app .note.info') || {}).innerText || '',
    cards: document.querySelector('#app .cards').innerText.replace(/\s+/g, ' '),
    rows: state.order.form.rows.map(r => ({opening:r.opening, type:r.doorType, w:r.width, h:r.height, std:'stdW' in r, qty:r.qty})),
    wb: (() => { try{ const w = workbookBytes(state.order); return {name:w.name, size:w.bytes.length}; }catch(e){ return {err:e.message}; } })()
  }));
  const who = await page.evaluate(() => ({who: (document.querySelector('.who') || {}).innerText || '', house: isHouse(), admin: isAdmin(), order: canOrder()}));
  check('a Measure Tech opens the Grinyer order on Grinyer\'s side', /Grinyer Measure Tech/.test(who.who) && who.house && !who.admin, who);
  check('a Measure Tech cannot place orders', !who.order, who);
  check('no page errors', !errs.length, errs);
  await b.close(); srv.close(); process.exit(fails ? 1 : 0);
})();
