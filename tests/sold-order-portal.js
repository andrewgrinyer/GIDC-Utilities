// Dealer portal 2.26: a Grinyer order the database made from a sold
// measurement job (sql/sold-jobs-to-portal.sql) opens, shows where it came
// from, keeps the contract's door numbers, and makes its order form and
// Access upload like any other order. The order is the one the SQL test
// makes (tests/fixtures/sold-order-form.json). Fake Supabase, nothing leaves.
//
//   node tests/sold-order-portal.js
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const ROOT = path.join(__dirname, '..');
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p.endsWith('/')) p += 'index.html';
  const f = path.join(ROOT, 'dealer-portal', p);
  if(!fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', 'text/html'); r.end(fs.readFileSync(f));
}).listen(8731);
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
  const ME = {id:'u1', name:'Office', role:'user', active:true, email_verified_at:'2026-10-01'};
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
  await page.goto('http://localhost:8731/');
  await page.evaluate(id => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id, email:'o@gidc.ca'}})), ME.id);
  await page.goto('http://localhost:8731/');
  await page.waitForSelector('tr[data-open]', {timeout:8000}).catch(async e => {
    console.log('PAGE:', (await page.innerText('body')).slice(0, 800), errs); throw e; });
  await page.click('tr[data-open="m1"] td:nth-child(2)'); await page.waitForSelector('#app .cards');
  const got = await page.evaluate(() => ({
    note: (document.querySelector('#app .note.info') || {}).innerText || '',
    cards: document.querySelector('#app .cards').innerText.replace(/\s+/g, ' '),
    rows: state.order.form.rows.map(r => ({opening:r.opening, type:r.doorType, w:r.width, h:r.height, std:'stdW' in r, qty:r.qty})),
    wb: (() => { try{ const w = workbookBytes(state.order); return {name:w.name, size:w.bytes.length}; }catch(e){ return {err:e.message}; } })()
  }));
  if(process.env.SHOTS) await page.screenshot({path:path.join(process.env.SHOTS, 'sold-order.png')});
  check('banner says it came from the Measurement App', /From the Measurement App/.test(got.note) && /Access estimate 101/.test(got.note) && /as signed/.test(got.note), got.note);
  check('Sold By shows the sales rep, Measured By waits for the tech (2.30)', /Sold By: Michael Sparaco/.test(got.note) && /Measured By: not measured yet/.test(got.note), got.note);
  check('placed by the Measurement app, 3 doors', /Measurement app/.test(got.cards) && /\b3\b/.test(got.cards), got.cards);
  check('door numbers stay 1 and 3', got.rows.map(r => r.opening).join() === '1,3', got.rows);
  check('lines have every portal field', got.rows.every(r => r.std), got.rows);
  check('sizes as sold (47.5 x 80 bifold, 30.25 x 80 swing)', got.rows[0].w == 47.5 && got.rows[0].h == 80 && got.rows[1].w == 30.25, got.rows);
  check('order form and Access upload workbook builds', got.wb.size > 1000 && /Smith/.test(got.wb.name), got.wb);
  // the final measure: a Proliner file whose measurement 3 is the swing door goes onto door 3
  const xml = fs.readFileSync(path.join(__dirname, 'fixtures', 'proliner-one-swing.xml'), 'utf8');
  const ap = await page.evaluate(x => { const p = parseProliner(x); const o = state.order;
    o.form.measured = p.rows.map(r => { const m = {}; MEASURED_FIELDS.forEach(k => { m[k] = r[k]; }); return m; });
    const res = applyMeasurements(o.form.rows, o.form.measured);
    const r3 = o.form.rows.find(r => r.opening === '3'), r1 = o.form.rows.find(r => r.opening === '1');
    return {matched:res.matched, r3:{w:r3.width, h:r3.height, xml:r3.fromXml, hand:r3.handing, hq:r3.hQty}, r1w:r1.width};
  }, xml);
  check('Proliner measurement 3 lands on door 3 only', ap.matched === 1 && ap.r3.xml && ap.r1w == 47.5, ap);
  // 2.27: the Final Measure app's confirmation shows on the order
  const fmNote = await page.evaluate(() => { state.order.form.finalMeasure = {confirmedAt:'2026-12-10T15:00:00Z', confirmedBy:'Kevin Tech',
    changes:[{opening:'1', changes:['Opening width 47.5" to 49"'], flags:['Opening width 49" against 47.5" first measured (+1.5")']}]}; render();
    return [...document.querySelectorAll('#app .note')].map(n => n.innerText).join(' | '); });
  check('Final Measure confirmation and changes show', /Final Measure confirmed by Kevin Tech/.test(fmNote) && /Door 1: Opening width 47.5" to 49"; CHECK/.test(fmNote), fmNote);
  // 2.29: the measured Proliner file and the customer's colour sign off with the signature
  const so = await page.evaluate(() => { Object.assign(state.order.form.finalMeasure, {
      proliner:{file:'SMITH 12.xml', at:'2026-12-10T15:10:00Z', doors:['3 30x80'], notOnOrder:['9']},
      colourSignOff:{name:'Mary Smith', at:'2026-12-10T15:20:00Z', sig:'data:image/png;base64,iVBORw0KGgo=',
        colours:[{colour:'Extra White', doors:['1','3'], ok:true}, {colour:'White Dove OC-17', doors:['5'], ok:false, to:'Chantilly Lace OC-65'}]}}); render();
    return {t:[...document.querySelectorAll('#app .note')].map(n => n.innerText).join(' | '), img:!!document.querySelector('#app img[alt="Customer signature"]')}; });
  check('sign off and measured file show, signature drawn', /Door colours signed off by Mary Smith/.test(so.t) && /White Dove OC-17, door 5: changed to Chantilly Lace OC-65/.test(so.t) &&
    /Measured Proliner file SMITH 12\.xml/.test(so.t) && /not on this order: 9/.test(so.t) && so.img, so);
  // 2.34: hardware signed off, and where the Change Order stands
  const co = await page.evaluate(() => {
    state.order.form.finalMeasure.colourSignOff.hardware = [{opening:'3', handleType:'Bifold Knob', handleStyle:'N/A', hwColour:'Satin Nickel'}];
    const changes = [{opening:'5', kind:'colour', was:'White Dove OC-17', now:'Chantilly Lace OC-65'},
                     {opening:'3', kind:'hardware', was:'Bifold Knob, N/A, Matte Black', now:'Bifold Knob, N/A, Satin Nickel'}];
    const out = {};
    const text = () => [...document.querySelectorAll('#app .note')].map(n => n.innerText).join(' | ');
    state.order.form.changeOrder = {id:'x', status:'waiting', at:'2026-12-19T15:00:00Z', changes}; render(); out.w = text();
    state.order.form.changeOrder = {id:'x', status:'declined', at:'2026-12-19T16:00:00Z', by:'Ashley Office', reason:'Customer called back', changes}; render(); out.d = text();
    state.order.form.changeOrder.status = 'approved'; render(); out.a = text();
    out.build = document.body.innerText.includes('Dealer portal 2.34');
    return out; });
  check('hardware sign off shows', /Hardware changes signed off by Mary Smith/.test(co.w) && /Door 3: Bifold Knob, N\/A, Satin Nickel/.test(co.w), co.w);
  check('waiting Change Order lists the changes and says where to decide', /Change Order waiting for a decision/.test(co.w) &&
    /Door 5 paint colour: White Dove OC-17 to Chantilly Lace OC-65/.test(co.w) && /Door 3 hardware: Bifold Knob, N\/A, Matte Black to Bifold Knob, N\/A, Satin Nickel/.test(co.w) &&
    /Decide it on the job in the Quotation Utility/.test(co.w), co.w);
  check('declined shows who, the reason and back to contract', /Change Order declined\. Decided .* by Ashley Office/.test(co.d) && /Reason: Customer called back/.test(co.d) && /back to the contract/.test(co.d), co.d);
  check('approved, no price change', /Change Order approved, no price change/.test(co.a), co.a);
  await page.screenshot({path:'/tmp/shots/portal-change-order.png', fullPage:false});
  check('no page errors', !errs.length, errs);
  await b.close(); srv.close(); process.exit(fails ? 1 : 0);
})();
