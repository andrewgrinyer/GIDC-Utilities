// Final Measure 1.28.2 (Andrew 19 Dec 2026): the note for a size far from the first
// measurement goes once the slab size is set and is the same as the estimate's.
// Fake Supabase, nothing leaves the machine.
//
//   node tests/final-measure-diffs.js      (SHOTS=dir saves pictures)
const { chromium, devices } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'final-measure');
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p);
  if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : p.endsWith('.png') ? 'image/png' : 'text/html'); r.end(fs.readFileSync(f));
}).listen(8746);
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
  // door 3 (single swing, sold slab 30 x 80) gets a first measured opening of 29.25 x 79.75
  const F = JSON.parse(JSON.stringify(form)); const d3 = F.rows.find(r => r.opening === '3');
  d3.sold = Object.assign({}, d3.sold, {openW: '29.25', openH: '79.75'});
  const O = Object.assign({}, ORDER, {form: F});
  await page.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const u = new URL(route.request().url());
    const j = (x, s=200) => route.fulfill({status:s, contentType:'application/json', body:JSON.stringify(x)});
    if(u.pathname === '/rest/v1/profiles') return j([{name:'Kevin Tech', role:null, measure_tech:true}]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_orders') return j([JSON.parse(JSON.stringify(O))]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_order') return j(JSON.parse(JSON.stringify(O)));
    if(u.pathname === '/rest/v1/rpc/gidc_prld_robot_status') return j({prld: null, stage1: null, stage2: null});
    return j([]);
  });
  await page.goto('http://localhost:8746/');
  await page.evaluate(() => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id:'u1'}})));
  await page.goto('http://localhost:8746/');
  await page.waitForSelector('[data-open="m1"]'); await page.click('[data-open="m1"]'); await page.waitForSelector('#dock');
  check('version 1.28.3 or later', /Final Measure 1\.(28\.[34]|29)/.test(await page.content()), null);
  // door 3 on screen, then sizes put in the way the size pad does (kbSet: value, slab rules, save)
  await page.evaluate(() => { const i = state.order.form.rows.findIndex(r => r.opening === '3'); state.i = i; state.view = 'door'; render(); });
  const put = (k, v) => page.evaluate(([k, v]) => { kbSet(k, v); render(); }, [k, v]);
  const notes = () => page.$$eval('#diffs .flag', n => n.map(x => x.textContent));
  await put('openW', '30.375');                    // 1.125" wider than first measured, still a 30" slab
  let n = await notes(); const f3 = () => page.evaluate(() => Object.assign({}, curR().final));
  check('30 3/8 opening: slab stays 30 (the estimate), no width note', (await f3()).slabW === '30' && !n.some(t => /Opening width/.test(t)), {n, f: await f3()});
  await put('openW', '31.5');                      // slab moves to 32, not the estimate: the note stays
  n = await notes();
  check('31 1/2 opening: slab 32, not the estimate, width note shown', (await f3()).slabW === '32' && n.some(t => /Opening width 31\.5" against 29\.25"/.test(t)), {n, f: await f3()});
  if(process.env.SHOTS) await page.screenshot({path: path.join(process.env.SHOTS, 'fm-diffs-note.png')});
  await put('openW', '29.25');
  await put('openH', '80.875');                     // 1.125" taller than first measured, still an 80" door
  n = await notes();
  check('80 7/8 opening height: door stays 80 (the estimate), no height note', (await f3()).doorH === '80' && !n.length, {n, f: await f3()});
  await put('openH', '82.5');                      // door moves up to 84, not the estimate: the note stays
  n = await notes();
  check('82 1/2 opening height: door 84, height note shown', (await f3()).doorH === '84' && n.some(t => /Opening height 82\.5" against 79\.75"/.test(t)), {n, f: await f3()});
  await put('openH', '80.875');
  if(process.env.SHOTS) await page.screenshot({path: path.join(process.env.SHOTS, 'fm-diffs-clear.png')});
  // a bifold (no slab of its own) keeps the note as before
  const bf = await page.evaluate(() => bigDiffs({doorType: 'Bifold', height: 80, sold: {openW: '47.5', openH: '80.25'}, final: {openW: '48.75', openH: '80.25'}}));
  check('bifold 1 1/4 wider still noted (no slab typed)', bf.some(t => /Opening width/.test(t)), bf);
  // double swing Dummy: the active door's Proliner handle defaults to Dummy Sch STD 2.375 BKST
  const dd = await page.evaluate(() => {
    const base = state.order.form.rows.find(r => r.opening === '3');
    const mk = (no, ht, fin) => Object.assign(JSON.parse(JSON.stringify(base)), {id: 'x' + no, opening: no, doorType: 'Double Swing', final: fin || {},
      sold: Object.assign({}, base.sold, {handleType: ht})});
    state.order.form.rows.push(mk('7', 'Dummy'), mk('8', 'Passage'), mk('9', 'Passage', {handle: 'changed', newHandle: {handleType: 'Dummy'}}),
      mk('10', 'Dummy', {lock: 'Standard 2.375 BKST'}));
    const xml = PROLINER.gidcPreset(state.order);
    const act = no => { const m = new RegExp('<Measurement Name="' + no + '">[\\s\\S]*?<Locks>[\\s\\S]*?<Type>([^<]*)</Type>[\\s\\S]*?<PassiveType>([^<]*)<').exec(xml); return m ? m[1] + ' / ' + m[2] : 'none'; };
    state.i = state.order.form.rows.findIndex(r => r.opening === '7'); state.view = 'door'; render();
    const on = Array.from(document.querySelectorAll('.lockg')).map(g => (g.querySelector('.chip.on') || {}).textContent);
    return {d7: act('7'), d8: act('8'), d9: act('9'), d10: act('10'), on};
  });
  check('double swing Dummy: active Dummy Sch STD 2.375 BKST, passive the same', dd.d7 === 'Dummy Sch STD 2.375 BKST / Dummy Sch STD 2.375 BKST', dd);
  check('double swing Passage: active stays Standard 2.375 BKST', dd.d8 === 'Standard 2.375 BKST / Dummy Sch STD 2.375 BKST', dd);
  check('handle changed to Dummy at the house: active Dummy', /^Dummy Sch STD 2\.375 BKST \//.test(dd.d9), dd);
  check('a handle picked by the tech still wins', /^Standard 2\.375 BKST \//.test(dd.d10), dd);
  check('door screen shows Dummy Sch STD picked for the active and passive handle', dd.on.join() === 'Dummy Sch STD 2.375 BKST,Dummy Sch STD 2.375 BKST', dd.on);
  if(process.env.SHOTS){ await page.locator('.card', {hasText: 'Active handle on the Proliner'}).screenshot({path: path.join(process.env.SHOTS, 'fm-dummy-double.png')}); }
  check('no page errors', !errs.length, errs);
  await b.close(); srv.close(); process.exit(fails ? 1 : 0);
})();
