// Final Measure 1.29.1 (Andrew 19 Dec 2026): door thickness on swing doors, from the
// product type (1.75 thick 1 3/4", every other 1 3/8"), changeable, into the Proliner file.
// Fake Supabase, nothing leaves the machine.
//
//   node tests/final-measure-thickness.js      (SHOTS=dir saves pictures)
const { chromium, devices } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'final-measure');
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p);
  if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : p.endsWith('.png') ? 'image/png' : 'text/html'); r.end(fs.readFileSync(f));
}).listen(8748);
const form = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'sold-order-form.json'), 'utf8'));
const ORDER = {id:'m1', dealer_id:'G1', order_ref:'Mary Smith', customer_name:'GRINYER', status:'draft', customer_addr:'12 Elm St',
  customer_city:'Barrie', door_count:2, created_at:'2026-12-09T20:00:00Z', created_by_name:'Measurement app', form};
let fails = 0; const patches = [];
const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 700))); if(!ok) fails++; };
(async () => {
  const b = await chromium.launch();
  const ctx = await b.newContext(Object.assign({}, devices['iPhone 13']));
  const page = await ctx.newPage();
  const errs = []; page.on('pageerror', e => errs.push(e.message));
  // a second swing door, sold 1.75 thick
  const F = JSON.parse(JSON.stringify(form)); const d3 = F.rows.find(r => r.opening === '3');
  F.rows.push(Object.assign(JSON.parse(JSON.stringify(d3)), {id: 'x4', opening: '4', location: 'Front Hall', productType: '1.75 Solid'}));
  const O = Object.assign({}, ORDER, {form: F, door_count: 3});
  await page.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const u = new URL(route.request().url());
    const j = (x, s=200) => route.fulfill({status:s, contentType:'application/json', body:JSON.stringify(x)});
    if(u.pathname === '/rest/v1/profiles') return j([{name:'Kevin Tech', role:null, measure_tech:true}]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_orders') return j([JSON.parse(JSON.stringify(O))]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_order') return j(JSON.parse(JSON.stringify(O)));
    if(u.pathname === '/rest/v1/rpc/gidc_prld_robot_status') return j({prld: null, stage1: null, stage2: null});
    return j([]);
  });
  await page.goto('http://localhost:8748/');
  await page.evaluate(() => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id:'u1'}})));
  await page.goto('http://localhost:8748/');
  await page.waitForSelector('[data-open="m1"]'); await page.click('[data-open="m1"]'); await page.waitForSelector('#dock');
  const open = no => page.evaluate(no => { state.i = state.order.form.rows.findIndex(r => r.opening === no); state.view = 'door'; render(); }, no);
  const picked = () => page.$$eval('[data-set="thick"]', n => n.filter(x => x.classList.contains('on')).map(x => x.textContent).join());
  const fileThick = no => page.evaluate(no => (new RegExp('<Measurement Name="' + no + '">[\\s\\S]*?<Thickness>([^<]*)<').exec(PROLINER.gidcPreset(state.order)) || [])[1], no);
  await open('3');
  check('door 3 (1.375 Solid): 1 3/8" picked, file 1.375', await picked() === '1 3/8"' && await fileThick('3') === '1.375', [await picked(), await fileThick('3')]);
  await open('4');
  check('door 4 (1.75 Solid): 1 3/4" picked, file 1.750', await picked() === '1 3/4"' && await fileThick('4') === '1.750', [await picked(), await fileThick('4')]);
  await open('3');
  await page.click('[data-set="thick"][data-v="1.750"]');
  const ch = await page.evaluate(() => changes(curR()));
  check('door 3 changed to 1 3/4": picked, file 1.750, on the review list', await picked() === '1 3/4"' && await fileThick('3') === '1.750' &&
    ch.includes('Door thickness 1 3/8" to 1 3/4"'), {p: await picked(), f: await fileThick('3'), ch});
  if(process.env.SHOTS) await page.locator('.card', {hasText: 'Door thickness'}).screenshot({path: path.join(process.env.SHOTS, 'fm-thickness.png')});
  await page.click('[data-set="thick"][data-v="1.750"]');   // tap again: back to the product type
  check('tap again: back to the product type, 1 3/8"', await picked() === '1 3/8"' && await fileThick('3') === '1.375' && !(await page.evaluate(() => changes(curR()))).some(t => /thickness/.test(t)), null);
  check('stock library file follows it too', await page.evaluate(() => { const r = state.order.form.rows.find(r => r.opening === '4'); return /<Thickness>1\.750</.test(PROLINER.stockPreset(state.order)); }), null);
  check('no page errors', !errs.length, errs);
  await b.close(); srv.close(); process.exit(fails ? 1 : 0);
})();
