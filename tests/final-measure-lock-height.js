// Final Measure 1.31.1 (Andrew 22 Dec 2026): a handle height on double swing doors, into the
// Proliner file's LockPos (XML and PRLD), as the measured files carry it. Singles unchanged.
// Fake Supabase, nothing leaves the machine.
//
//   node tests/final-measure-lock-height.js      (SHOTS=dir saves pictures)
const { chromium, devices } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'final-measure');
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p);
  if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : p.endsWith('.png') ? 'image/png' : 'text/html'); r.end(fs.readFileSync(f));
}).listen(8752);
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
  // a double swing beside the single
  const F = JSON.parse(JSON.stringify(form)); const d3 = F.rows.find(r => r.opening === '3');
  F.rows.push(Object.assign(JSON.parse(JSON.stringify(d3)), {id: 'x4', opening: '4', location: 'Front Hall', doorType: 'Double Swing', qty: 2}));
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
  await page.goto('http://localhost:8752/');
  await page.evaluate(() => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id:'u1'}})));
  await page.goto('http://localhost:8752/');
  await page.waitForSelector('[data-open="m1"]'); await page.click('[data-open="m1"]'); await page.waitForSelector('#dock');
  const open = no => page.evaluate(no => { state.i = state.order.form.rows.findIndex(r => r.opening === no); state.view = 'door'; render(); }, no);
  const picked = () => page.$$eval('[data-set="lockH"]', n => n.filter(x => x.classList.contains('on')).map(x => x.dataset.v).join());
  const lockPos = no => page.evaluate(no => (new RegExp('<Measurement Name="' + no + '">[\\s\\S]*?<LockPos(/>|>([^<]*)<)').exec(PROLINER.gidcPreset(state.order)) || [])[2] || '', no);
  await open('3');
  check('single (door 3): no handle height field, file LockPos empty as before', !(await page.$('[data-set="lockH"]')) && await lockPos('3') === '', await lockPos('3'));
  await open('4');
  check('double (door 4): handle height field, 36 picked, file LockPos 36', await picked() === '36' && await lockPos('4') === '36', [await picked(), await lockPos('4')]);
  await page.click('[data-set="lockH"][data-v="38"]');
  check('pick 38: picked, saved on final.lockH, file LockPos 38', await picked() === '38' && await lockPos('4') === '38' &&
    await page.evaluate(() => curR().final.lockH) === '38', [await picked(), await lockPos('4')]);
  if(process.env.SHOTS) await page.locator('.card', {hasText: 'Astragal'}).screenshot({path: path.join(process.env.SHOTS, 'fm-handle-height.png')});
  const prld = await page.evaluate(async () => { const b = await PrldConvert.xmlToPrld(PROLINER.gidcPreset(state.order), {library: 'gidc'});
    const x = (await PrldConvert.prldToXml(b)).xml; return (/<Measurement Name="4">[\s\S]*?<LockPos>([^<]*)</.exec(x) || [])[1]; });
  check('PRLD made from it carries 38 for door 4 (read back)', prld === '38', prld);
  await page.click('[data-set="lockH"][data-v="38"]');   // tap again: back to 36
  check('tap again: back to 36', await picked() === '36' && await lockPos('4') === '36', null);
  check('stock library file unchanged (no LockPos field there)', await page.evaluate(() => !/<LockPos/.test(PROLINER.stockPreset(state.order))), null);
  check('no page errors', !errs.length, errs);
  await b.close(); srv.close(); process.exit(fails ? 1 : 0);
})();
