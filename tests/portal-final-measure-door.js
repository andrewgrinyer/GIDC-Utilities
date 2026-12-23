// Dealer portal 2.35 + Final Measure 1.30 (Andrew 19 Dec 2026): an FM button
// beside each door on a Grinyer order opens that door in Final Measure, in a
// popup over the order. Dealers never see it. When Final Measure saves, the
// portal brings in only Final Measure's own fields. Fake Supabase, both sites
// served from this repo, nothing leaves the machine.
//
//   node tests/portal-final-measure-door.js      (SHOTS=dir saves pictures)
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const ROOT = path.join(__dirname, '..');
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p.endsWith('/')) p += 'index.html';
  const f = path.join(ROOT, 'dealer-portal', p);
  if(!fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', 'text/html'); r.end(fs.readFileSync(f));
}).listen(8761);
const FMDIR = path.join(ROOT, 'final-measure');
const UUID = '6f1c2a10-3b4d-4e5f-8a9b-0c1d2e3f4a5b';
const form = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'sold-order-form.json'), 'utf8'));
const base = () => ({id:UUID, dealer_id:'G1', order_ref:'Mary Smith', customer_name:'GRINYER', status:'draft',
  customer_addr:'12 Elm St', customer_city:'Barrie', door_count:3, panel_count:3, created_at:'2026-12-09T20:00:00Z',
  created_by_name:'Measurement app', files:[], form: JSON.parse(JSON.stringify(form))});
let ORDERS = [base()];
let fails = 0;
const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 600))); if(!ok) fails++; };

async function run(b, ME, dealers, test){
  const ctx = await b.newContext({viewport:{width:1400, height:950}});
  const page = await ctx.newPage();
  const errs = []; page.on('pageerror', e => errs.push(e.message)); page.on('dialog', d => d.accept());
  await ctx.route('https://finalmeasure.gidc.ca/**', route => {
    let p = new URL(route.request().url()).pathname; if(p === '/') p = '/index.html';
    const f = path.join(FMDIR, p);
    if(!f.startsWith(FMDIR) || !fs.existsSync(f)) return route.fulfill({status:404, body:'nf'});
    route.fulfill({status:200, contentType: p.endsWith('.js') ? 'text/javascript' : p.endsWith('.png') ? 'image/png' : 'text/html', body: fs.readFileSync(f)});
  });
  await ctx.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const req = route.request(), u = new URL(req.url()), m = req.method();
    const j = (x, s=200) => route.fulfill({status:s, contentType:'application/json', body:JSON.stringify(x)});
    const fmSide = /finalmeasure/.test(req.frame() ? req.frame().url() : '') || /finalmeasure/.test(req.headers().referer || '');
    if(u.pathname === '/rest/v1/profiles') return j([fmSide ? {name:'Andrew', role:'admin', measure_tech:false} : ME]);
    if(u.pathname === '/rest/v1/dealers') return j(dealers);
    if(u.pathname === '/rest/v1/dealer_orders' && m === 'GET'){
      const id = (u.searchParams.get('id') || '').replace(/^eq\./, '');
      return j(id ? ORDERS.filter(o => o.id === id) : ORDERS);
    }
    if(u.pathname === '/rest/v1/rpc/gidc_fm_orders') return j(ORDERS);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_order') return j(ORDERS.find(o => o.id === JSON.parse(req.postData()).p_id) || null);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_save'){
      const a = JSON.parse(req.postData()), o = ORDERS.find(x => x.id === a.p_id);
      Object.entries(a.p_rows).forEach(([id, v]) => { const r = o.form.rows.find(x => x.id === id); if(r){ r.final = v.final; Object.assign(r, v.set); } });
      o.form.finalMeasure = a.p_fm;
      return j({status: o.status});
    }
    if(u.pathname === '/rest/v1/rpc/gidc_fm_co_status') return j(null);
    if(u.pathname === '/rest/v1/rpc/gidc_prld_robot_status') return j({prld:null, stage1:null, stage2:null});
    if(u.pathname === '/auth/v1/user') return j({id:ME.id});
    return j([]);
  });
  const sess = JSON.stringify({access_token:'x', refresh_token:'y', user:{id:ME.id, email:'o@gidc.ca'}});
  await page.goto('https://finalmeasure.gidc.ca/robots.txt');
  await page.evaluate(s => localStorage.setItem('gidc:session', s), sess);
  await page.goto('http://localhost:8761/');
  await page.evaluate(s => localStorage.setItem('gidc:session', s), sess);
  await page.goto('http://localhost:8761/');
  await page.waitForSelector('tr[data-open]', {timeout:8000}).catch(async e => { console.log('PAGE:', (await page.innerText('body')).slice(0, 500), errs); throw e; });
  await page.click('tr[data-open="' + ORDERS[0].id + '"] td:nth-child(2)'); await page.waitForSelector('#app .cards');
  await test(page, errs);
  check(ME.name + ': no page errors', !errs.length, errs);
  await ctx.close();
}
const fmFrame = page => page.frames().find(f => /finalmeasure\.gidc\.ca/.test(f.url()));
async function fmState(page){
  const f = fmFrame(page); if(!f) return null;
  return f.evaluate(() => ({view: state.view, door: state.order && state.order.form.rows[state.i] && state.order.form.rows[state.i].opening,
    hash: location.hash, back: document.getElementById('hdback').innerText}));
}
async function waitDoor(page, door){
  for(let k = 0; k < 40; k++){ const s = await fmState(page).catch(() => null); if(s && s.view === 'door' && s.door === door) return s; await page.waitForTimeout(150); }
  return fmState(page).catch(e => ({err: e.message}));
}

(async () => {
  const b = await chromium.launch();
  const G = [{id:'G1', name:'Grinyer', slug:'GRINYER', active:true}];

  // 1. the office on a Grinyer order from the Quotation Utility
  await run(b, {id:'u1', name:'Office', role:'user', active:true, email_verified_at:'2026-10-01'}, G, async (page) => {
    const btns = await page.$$eval('[data-fmdoor]', x => x.map(b => b.dataset.fmdoor));
    check('an FM button beside each door (1 and 3)', btns.join() === '1,3', btns);
    if(process.env.SHOTS) await page.screenshot({path: path.join(process.env.SHOTS, 'fm-door-1-buttons.png'), clip:{x:0, y:0, width:1400, height:950}});
    await page.click('[data-fmdoor="3"]');
    check('popup opens over the order', await page.$eval('#fmpop', p => !p.hidden), null);
    check('popup title names the order and door', /Mary Smith, Door 3/.test(await page.innerText('#fmpop-t')), await page.innerText('#fmpop-t'));
    let s = await waitDoor(page, '3');
    check('Final Measure opens straight on door 3', s && s.view === 'door' && s.door === '3', s);
    check('the link is taken off the address once used', s && s.hash === '', s);
    check('Final Measure knows it is in the popup (no link out to Tools)', await fmFrame(page).evaluate(() => EMBED && (state.view = 'list', render(), !document.querySelector('#hdback a')) ), null);
    await fmFrame(page).evaluate(() => { state.view = 'door'; render(); });
    if(process.env.SHOTS) await page.screenshot({path: path.join(process.env.SHOTS, 'fm-door-2-popup.png')});
    // a door typed on the portal and not saved yet must survive Final Measure's save
    await page.evaluate(() => { state.order.form.rows.find(r => r.opening === '3').note = 'keep me'; });
    await page.click('[data-fmclose]');
    check('Close hides the popup', await page.$eval('#fmpop', p => p.hidden), null);
    await page.click('[data-fmdoor="1"]');
    s = await waitDoor(page, '1');
    check('a second door opens in the same popup', s && s.view === 'door' && s.door === '1', s);
    // Final Measure saves a final width on door 1
    await fmFrame(page).evaluate(() => { const r = state.order.form.rows[state.i]; r.final = Object.assign({}, r.final, {width: 48, openW: 48}); state.dirty = true; return push(true); });
    let got = null;
    for(let k = 0; k < 30; k++){ got = await page.evaluate(() => ({w: state.order.form.rows.find(r => r.opening === '1').width,
      fin: state.order.form.rows.find(r => r.opening === '1').final, note: state.order.form.rows.find(r => r.opening === '3').note,
      fm: !!state.order.form.finalMeasure})); if(got.w == 48) break; await page.waitForTimeout(150); }
    const dbW = ORDERS[0].form.rows.find(r => r.opening === '1').width;
    check('the portal picks up what Final Measure saved at once', got.w == 48 && dbW == 48 && got.fin && got.fin.width === 48 && got.fm, {got, dbW});
    check('a portal edit not saved yet is kept', got.note === 'keep me', got);
    await page.keyboard.press('Escape');
    check('Escape closes the popup', await page.$eval('#fmpop', p => p.hidden), null);
    // a submitted order still opens it
    await page.evaluate(() => { state.order.status = 'under_review'; render(); });
    await page.click('[data-fmdoor="3"]');
    check('works on a submitted order too', await page.$eval('#fmpop', p => !p.hidden), null);
    const nt = await Promise.all([page.context().waitForEvent('page'), page.click('[data-fmout]')]).then(([p]) => p.url());
    check('Open in New Tab gives the same door link', /finalmeasure\.gidc\.ca\/#order=.*&door=3$/.test(nt), nt);
  });

  // 2. a split Part 2 is not a Final Measure job
  ORDERS = [Object.assign(base(), {split_of:'aaaaaaaa-0000-0000-0000-000000000000', order_ref:'Mary Smith Part 2'})];
  await run(b, {id:'u1', name:'Office split', role:'user', active:true, email_verified_at:'2026-10-01'}, G, async (page) => {
    check('no FM button on a split Part 2', !(await page.$('[data-fmdoor]')), null);
  });

  // 3. a dealer never sees it, even on an order that somehow carries fromJob
  ORDERS = [Object.assign(base(), {dealer_id:'D2', customer_name:'SFD'})];
  await run(b, {id:'d1', name:'Dealer', role:null, dealer_role:'dealer', dealer_id:'D2', active:true, email_verified_at:'2026-10-01'},
    [{id:'D2', name:'Superior Finishing', slug:'sfd', active:true}], async (page) => {
    check('a dealer has no FM button', !(await page.$('[data-fmdoor]')), null);
  });

  await b.close(); srv.close(); process.exit(fails ? 1 : 0);
})();
