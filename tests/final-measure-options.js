// Final Measure 1.29.1/1.29.2 (Andrew 19 Dec 2026): Add Pine (GDL only, off unless ticked,
// never the Glissade line; not asked on an interior bypass, Access always ticks it there), Add Floor Strip (bypass), bump stops
// on by default everywhere they exist; nothing is taken off in Final Measure (the Access
// writer does it). And: a confirmed, saved order turns the screen green, Order
// Submitted, then the job list. Fake Supabase, nothing leaves the machine.
//
//   node tests/final-measure-options.js      (SHOTS=dir saves pictures)
const { chromium, devices } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'final-measure');
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p);
  if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : p.endsWith('.png') ? 'image/png' : 'text/html'); r.end(fs.readFileSync(f));
}).listen(8749);
const form = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'sold-order-form.json'), 'utf8'));
const ORDER = {id:'m1', dealer_id:'G1', order_ref:'Mary Smith', customer_name:'GRINYER', status:'draft', customer_addr:'12 Elm St',
  customer_city:'Barrie', door_count:2, created_at:'2026-12-09T20:00:00Z', created_by_name:'Measurement app', form};
let fails = 0; const patches = [];
const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 700))); if(!ok) fails++; };
(async () => {
  const b = await chromium.launch();
  const ctx = await b.newContext(Object.assign({}, devices['iPad (gen 7) landscape']));
  const page = await ctx.newPage();
  const errs = []; page.on('pageerror', e => errs.push(e.message));
  const F = JSON.parse(JSON.stringify(form)); const bf = F.rows.find(r => r.opening === '1');
  const mk = (no, o) => Object.assign(JSON.parse(JSON.stringify(bf)), {id: 'x' + no, opening: no}, o);
  F.rows.push(mk('5', {doorType: 'Bypass', doorStyle: 'Kingston'}), mk('6', {doorType: 'GDL ByPass', productType: 'GDL', doorStyle: 'Chuhai'}),
    mk('7', {doorType: 'GDL ByPass', productType: 'GDL', doorStyle: 'Glissade Square'}));
  const O = Object.assign({}, ORDER, {form: F, door_count: 5});
  const saves = [];
  await page.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const req = route.request(), u = new URL(req.url());
    const j = (x, s=200) => route.fulfill({status:s, contentType:'application/json', body:JSON.stringify(x)});
    if(u.pathname === '/rest/v1/profiles') return j([{name:'Kevin Tech', role:null, measure_tech:true}]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_orders') return j([JSON.parse(JSON.stringify(O))]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_order') return j(JSON.parse(JSON.stringify(O)));
    if(u.pathname === '/rest/v1/rpc/gidc_fm_save'){ saves.push(JSON.parse(req.postData())); return j({status: 'draft'}); }
    if(u.pathname === '/rest/v1/rpc/gidc_prld_robot_status') return j({prld: null, stage1: null, stage2: null});
    return j([]);
  });
  await page.goto('http://localhost:8749/');
  await page.evaluate(() => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id:'u1'}})));
  await page.goto('http://localhost:8749/');
  await page.waitForSelector('[data-open="m1"]'); await page.click('[data-open="m1"]'); await page.waitForSelector('#dock');
  const open = no => page.evaluate(no => { state.i = state.order.form.rows.findIndex(r => r.opening === no); state.view = 'door'; render(); }, no);
  const on = key => page.$$eval('[data-set="' + key + '"]', n => n.filter(x => x.classList.contains('on')).map(x => x.dataset.v).join() || 'none');
  const fin = () => page.evaluate(() => Object.assign({}, curR().final));
  // interior bypass: six sizes in, then the options
  await open('5');
  await page.evaluate(() => { const f = curR().final = curR().final || {}; Object.assign(f, {wT: '60', wM: '60', wB: '60', hL: '81', hM: '80.75', hR: '81.25'}); threeToOpening(curR()); render(); });
  check('bypass: no Add Pine (Access ticks it), Floor Strip off, Bump Stops on by default', await on('addPine') === 'none' && await on('floorStrip') === 'no' && await on('bumpStops') === 'yes',
    [await on('addPine'), await on('floorStrip'), await on('bumpStops')]);
  let f = await fin();
  check('bypass: bump stops are the side heights less 3/4" with no tap', f.bumpL === '80.25' && f.bumpR === '80.5', f);
  await page.click('[data-set="floorStrip"][data-v="yes"]');
  await page.click('[data-set="floorStrip"][data-v="yes"]');   // a second tap keeps Yes
  f = await fin();
  check('bypass: floorStrip yes saved, no addPine; nothing taken off here (opening height 80.75, bump stops as before)',
    f.floorStrip === 'yes' && f.addPine == null && f.openH === '80.75' && f.bumpL === '80.25' && f.bumpR === '80.5', f);
  const bt = await page.innerText('#app');
  check('bypass with floor strip: bump stops show 1/2" less (79 3/4, 80) with the 3/4" pine and 1/2" floor strip noted',
    /Bump stop, left\s*79 3\/4" left height less 3\/4" pine, 1\/2" floor strip/.test(bt) && /Bump stop, right\s*80" right height less 3\/4" pine, 1\/2" floor strip/.test(bt), bt.slice(-1500));
  const ch = await page.evaluate(() => changes(curR()));
  check('bypass: the review lists the floor strip, nothing about pine', ch.some(t => /Floor strip added/.test(t)) && !ch.some(t => /pine/i.test(t)), ch);
  if(process.env.SHOTS) await page.locator('.card', {hasText: 'Floor strip'}).screenshot({path: path.join(process.env.SHOTS, 'fm-bypass-options.png')});
  await page.click('[data-set="bumpStops"][data-v="no"]');
  f = await fin();
  check('bypass: Bump Stops No saved as no, lengths gone', f.bumpStops === 'no' && f.bumpL == null && f.bumpR == null, f);
  // GDL (not Glissade): pine off unless ticked, bump stops on (typed), no floor strip
  await open('6');
  check('GDL Chuhai: Add Pine off, Bump Stops on, no Floor Strip', await on('addPine') === 'no' && await on('bumpStops') === 'yes' && await on('floorStrip') === 'none',
    [await on('addPine'), await on('bumpStops'), await on('floorStrip')]);
  await page.click('[data-set="addPine"][data-v="yes"]');
  check('GDL Chuhai: Add Pine ticked saves yes', (await fin()).addPine === 'yes', await fin());
  await open('7');
  check('GDL Glissade Square: no Add Pine, Bump Stops on', await on('addPine') === 'none' && await on('bumpStops') === 'yes', [await on('addPine'), await on('bumpStops')]);
  // Order Submitted: the confirm button, saved, green screen, then the job list
  await page.evaluate(() => { state.order.form.rows = state.order.form.rows.filter(r => r.opening === '3');
    const r = state.order.form.rows[0]; r.final = {}; });
  await page.evaluate(() => { const r = state.order.form.rows[0]; const left = todo(r); return left; }).then(async left => {
    // fill what the swing door still needs through the app's own setters
    await page.evaluate(() => { const r = state.order.form.rows[0]; Object.assign(r.final, {openW: '30.25', openH: '81', handle: 'ok'}); applySlab(r); });
    let rest = await page.evaluate(() => todo(state.order.form.rows[0]));
    if(rest.length) await page.evaluate(() => { const r = state.order.form.rows[0]; Object.assign(r.final, {hQty: 2, hSize: '3 Inch 0.25 R', hBackset: '0.2500'}); });
    rest = await page.evaluate(() => todo(state.order.form.rows[0]));
    check('door ready to confirm', !rest.length, rest);
  });
  await page.evaluate(() => { state.view = 'confirm'; render(); });
  await page.click('#ck'); await page.click('[data-confirm]');
  await page.waitForSelector('#submitted', {timeout: 5000}).catch(() => {});
  const sub = await page.$eval('#submitted', e => ({text: e.innerText, bg: getComputedStyle(e).backgroundColor})).catch(() => null);
  check('green Order Submitted screen', sub && /Order Submitted/.test(sub.text) && /Mary Smith/.test(sub.text) && sub.bg === 'rgb(30, 142, 62)', sub);
  if(process.env.SHOTS) await page.screenshot({path: path.join(process.env.SHOTS, 'fm-order-submitted.png')});
  check('saved to the portal first', saves.length > 0 && !!(saves[saves.length - 1].p_fm || {}).confirmedAt, saves.length);
  await page.waitForSelector('[data-open="m1"]', {timeout: 5000}).catch(() => {});
  check('then back on the job list by itself', !!(await page.$('[data-open="m1"]')) && !(await page.$('#submitted')), await page.evaluate(() => state.view));
  // 1.29.2, Andrew 19 Dec: the new options must not squeeze the bypass drawing (iPad portrait):
  // nothing else in the drawing's half, floor strip on or off, bump stops on, handle being changed
  { const c2 = await b.newContext(devices['iPad (gen 7)']); const p2 = await c2.newPage();
    await p2.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
      const u = new URL(route.request().url()); const j = x => route.fulfill({status:200, contentType:'application/json', body:JSON.stringify(x)});
      if(u.pathname === '/rest/v1/profiles') return j([{name:'Kevin Tech', role:null, measure_tech:true}]);
      if(u.pathname === '/rest/v1/rpc/gidc_fm_orders') return j([JSON.parse(JSON.stringify(O))]);
      if(u.pathname === '/rest/v1/rpc/gidc_fm_order') return j(JSON.parse(JSON.stringify(O)));
      return j([]); });
    await p2.goto('http://localhost:8749/');
    await p2.evaluate(() => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id:'u1'}})));
    await p2.goto('http://localhost:8749/'); await p2.waitForSelector('[data-open="m1"]'); await p2.click('[data-open="m1"]'); await p2.waitForSelector('#dock');
    const hs = [];
    for(const st of ['no', 'yes']){
      const m = await p2.evaluate(st => { state.i = state.order.form.rows.findIndex(r => r.opening === '5'); const r = state.order.form.rows[state.i];
        r.final = {floorStrip: st, handle: 'changed', wT: '60', wM: '60', wB: '60', hL: '81', hM: '80.75', hR: '81.25'}; threeToOpening(r); state.view = 'door'; render();
        const t = document.querySelector('.three'), col = t.closest('.tcol');
        return {kids: col ? col.children.length : -1, h: t.offsetHeight, scroll: document.documentElement.scrollHeight, inner: innerHeight}; }, st);
      check('iPad portrait bypass, floor strip ' + st + ': the drawing keeps its half to itself (' + m.h + 'px) and the screen does not scroll', m.kids === 1 && m.h >= 600 && m.scroll <= m.inner + 1 && (!hs.length || hs[0] === m.h), m); hs.push(m.h);
    }
    if(process.env.SHOTS) await p2.screenshot({path: path.join(process.env.SHOTS, 'fm-ipad-portrait-bypass-strip.png')});
    await c2.close(); }
  check('no page errors', !errs.length, errs);
  await b.close(); srv.close(); process.exit(fails ? 1 : 0);
})();
