// Dealer portal 2.57 (Andrew 24 Dec 2026): every measured line shows the
// handle quantity and the handle chosen in the Proliner. A Double Swing Dummy
// with a handle quantity that is not 0, or a handle that is not None, gets an
// amber flag, a note and a question at Submit. It never stops the order.
// Grinyer's own orders are left alone. Fake Supabase, nothing leaves the machine.
//
//   node tests/portal-dummy-handle.js      (SHOTS=dir saves pictures)
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const ROOT = path.join(__dirname, '..');
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p.endsWith('/')) p += 'index.html';
  const f = path.join(ROOT, 'dealer-portal', p);
  if(!fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', 'text/html'); r.end(fs.readFileSync(f));
}).listen(8763);
const UUID = '7a1c2a10-3b4d-4e5f-8a9b-0c1d2e3f4a5d';
const form = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'sold-order-form.json'), 'utf8'));
// line 2 becomes a dummy pair measured with a handle on it
Object.assign(form.rows[1], {opening:'7', doorType:'Double Swing Dummy', qty:2, fromXml:true,
  lockType:'Dummy Sch Cust 2.375 BKST', lockPassive:'Dummy Sch Cust 2.375 BKST', lockQty:'1'});
const ORDER = {id:UUID, dealer_id:'D2', order_ref:'Dummy', customer_name:'CLE', status:'draft',
  customer_addr:'123 Main St', customer_city:'Elyria', door_count:4, panel_count:4, created_at:'2026-12-24T14:00:00Z',
  created_by_name:'Dealer', files:[], form};
const ME = {id:'d1', name:'Dealer', role:null, dealer_role:'dealer', dealer_id:'D2', active:true, email_verified_at:'2026-10-01'};
let fails = 0, patches = [];
const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 600))); if(!ok) fails++; };

(async () => {
  const b = await chromium.launch();
  const ctx = await b.newContext({viewport:{width:1400, height:950}});
  const page = await ctx.newPage();
  const errs = []; page.on('pageerror', e => errs.push(e.message));
  let answer = false; const dialogs = [];
  page.on('dialog', d => { dialogs.push(d.message()); (answer || !/Double Swing Dummy/.test(d.message()) ? d.accept() : d.dismiss()); });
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
  await page.goto('http://localhost:8763/robots.txt');
  await page.evaluate(s => localStorage.setItem('gidc:session', s), sess);
  await page.goto('http://localhost:8763/');
  await page.waitForSelector('tr[data-open]', {timeout:8000});
  await page.click('tr[data-open="' + UUID + '"] td:nth-child(2)'); await page.waitForSelector('#app .cards');

  // the Proliner reader keeps quantity and passive handle
  const parsed = await page.evaluate(x => parseProliner(x).rows.map(r => [r.xmlOpen, r.lockQty, r.lockType, r.lockPassive]),
    fs.readFileSync(path.join(__dirname, 'fixtures', 'prld', 'SANDERS_91.xml'), 'utf8'));
  check('reader keeps handle quantity, handle and passive handle',
    parsed.length && parsed[0][1] === '1' && parsed[0][2] === 'Dummy Sch Cust 2.375 BKST' && parsed[0][3] === 'Dummy Sch Cust 2.375 BKST', parsed);

  const body = await page.innerText('#app');
  check('Handle data columns are on the grid', /Handle data/.test(body) && /Dummy Sch Cust 2\.375 BKST/.test(body), body.slice(0, 1500));
  check('note names opening 7', /1 Double Swing Dummy line has a handle in the Proliner/.test(body) &&
    /Opening 7.*Dummy Sch Cust 2\.375 BKST, quantity 1/.test(body), body.slice(0, 1500));
  if(process.env.SHOTS){
    await page.screenshot({path: path.join(process.env.SHOTS, 'dummy-handle-note.png'), clip:{x:0, y:0, width:1400, height:360}});
    await page.click('tr:has-text("Bed 1") td:nth-child(2)').catch(() => {});
    await page.evaluate(() => { const w = document.querySelector('.tablewrap.grid'); const th = [...w.querySelectorAll('th')].find(t => t.textContent === 'Handle data');
      w.scrollLeft = th.offsetLeft - 700; w.scrollIntoView(); });
    await page.waitForTimeout(200);
    await page.screenshot({path: path.join(process.env.SHOTS, 'dummy-handle-grid.png'), fullPage:true});
  }

  // Submit asks; saying no stops there, nothing sent
  await page.click('[data-submit]'); await page.waitForTimeout(400);
  check('Submit asks about the dummy handle', dialogs.some(d => /Double Swing Dummy with a handle in the Proliner \(opening 7\)/.test(d)), dialogs);
  check('Cancel sends nothing', !patches.some(p => p.status === 'under_review') && !dialogs.some(d => /Submit it to Grinyer/.test(d)), {patches, dialogs});
  // the other cases, read straight off the rule
  const v = await page.evaluate(() => {
    const r = Object.assign({}, state.order.form.rows.find(r => r.opening === '7'));
    const out = {};
    Object.assign(r, {lockQty:'0', lockType:'None', lockPassive:'None'}); out.none = hdlOff(r);
    r.lockQty = '1'; out.qty1 = hdlOff(r);
    Object.assign(r, {lockQty:'0', lockType:'Dummy Sch STD 2.375 BKST', lockPassive:''}); out.named = hdlOff(r);
    Object.assign(r, {doorType:'Double Swing AST', lockQty:'1', lockType:'Standard 2.375 BKST'}); out.ast = hdlOff(r);
    Object.assign(r, {doorType:'Double Swing Dummy', lockQty:'1', lockType:'Dummy Sch STD 2.375 BKST'});
    const keepD = state.order.dealer_id; state.dealers.push({id:'H', slug:GIDC_SLUG, name:'Grinyer'}); state.order.dealer_id = 'H';
    out.house = hdlOff(r); state.order.dealer_id = keepD; state.dealers.pop();
    return out; });
  check('quantity 0 and None: nothing', v.none === '', v);
  check('quantity 1 with None: alerts', /handle quantity is 1/.test(v.qty1), v);
  check('quantity 0 with a handle named: alerts', /handle is Dummy Sch STD/.test(v.named), v);
  check('Double Swing AST with a handle: nothing', v.ast === '', v);
  check('Grinyer order: nothing', v.house === '', v);
  const staff = await page.evaluate(() => { const keep = state.dealer; state.dealer = {id:'H', slug:GIDC_SLUG};
    const a = hdlOff(state.order.form.rows.find(r => r.opening === '7')); state.dealer = keep; return a; });
  check('Grinyer staff looking at a dealer order still see it', /Double Swing Dummy/.test(staff), staff);

  // saying yes carries on: an alert, not a block
  answer = true; dialogs.length = 0;
  await page.click('[data-submit]'); await page.waitForTimeout(400);
  check('OK carries on to the submit confirm', dialogs.some(d => /Submit it to Grinyer/.test(d)), dialogs);

  check('no page errors', !errs.length, errs);
  await b.close(); srv.close(); process.exit(fails ? 1 : 0);
})();
