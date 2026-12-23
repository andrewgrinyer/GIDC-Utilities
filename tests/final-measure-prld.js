// Final Measure 1.28 (Andrew 16 Dec 2026): Send PRLD File to the Office.
// The .prld the Proliner saved goes to the prld-robot function, onto the
// portal order; the card then shows what the server robot has done with it.
// Fake Supabase, nothing leaves the machine.
//
//   node tests/final-measure-prld.js      (SHOTS=dir saves pictures)
const { chromium, devices } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'final-measure');
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p);
  if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : p.endsWith('.png') ? 'image/png' : 'text/html'); r.end(fs.readFileSync(f));
}).listen(8743);
const form = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'sold-order-form.json'), 'utf8'));
const ORDER = {id:'m1', dealer_id:'G1', order_ref:'Mary Smith', customer_name:'GRINYER', status:'draft', customer_addr:'12 Elm St',
  customer_city:'Barrie', door_count:2, created_at:'2026-12-09T20:00:00Z', created_by_name:'Measurement app', form};
let fails = 0; const uploads = [];
let STATUS = {prld: null, stage1: null, stage2: null};
const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 700))); if(!ok) fails++; };
const PRLD = Buffer.from([0x5f, 0x3b, 0xa6, 0xd2, 0xbc, 0xa6, 0x7f, 0x33, 0, 1, 0, 1, 0, 1, 0x78, 0x9c, 0xff, 0x00, 0x80]);
(async () => {
  const b = await chromium.launch();
  const ctx = await b.newContext(Object.assign({}, devices['iPhone 13']));
  const page = await ctx.newPage();
  const errs = []; page.on('pageerror', e => errs.push(e.message));
  await page.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const req = route.request(), u = new URL(req.url());
    const j = (x, s=200) => route.fulfill({status:s, contentType:'application/json', body:JSON.stringify(x)});
    if(u.pathname === '/rest/v1/profiles') return j([{name:'Kevin Tech', role:null, measure_tech:true}]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_orders') return j([JSON.parse(JSON.stringify(ORDER))]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_order') return j(JSON.parse(JSON.stringify(ORDER)));
    if(u.pathname === '/rest/v1/rpc/gidc_prld_robot_status') return j(STATUS);
    if(u.pathname === '/functions/v1/prld-robot'){
      const body = JSON.parse(req.postData()); uploads.push(body);
      STATUS = {prld: {name: body.name, path: 'G1/u/' + body.name, kind: 'prld', at: '2026-12-16T05:00:00Z'}, stage1: null, stage2: null};
      return j({ok: true, file: STATUS.prld}); }
    return j([]);
  });
  await page.goto('http://localhost:8743/');
  await page.evaluate(() => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id:'u1'}})));
  await page.goto('http://localhost:8743/');
  await page.waitForSelector('[data-open="m1"]');
  await page.click('[data-open="m1"]');
  await page.waitForSelector('#prld-in', {state: 'attached'});
  const shot = async n => { if(process.env.SHOTS) await page.screenshot({path:path.join(process.env.SHOTS, n), fullPage:true}); };
  let txt = await page.innerText('#app');
  check('Send PRLD File to the Office is on the Proliner card', /Send PRLD File to the Office/.test(txt), txt.slice(0, 400));
  check('nothing sent yet, no waiting line', !/Waiting for the server/.test(txt), null);
  await page.setInputFiles('#prld-in', {name: 'SMITH 12.prld', mimeType: 'application/octet-stream', buffer: PRLD});
  await page.waitForFunction(() => /Sent SMITH 12\.prld/.test(document.getElementById('app').innerText));
  check('one upload, to this order, as upload_prld', uploads.length === 1 && uploads[0].action === 'upload_prld' && uploads[0].order_id === 'm1', uploads);
  check('the bytes arrive unchanged', uploads[0] && Buffer.from(uploads[0].data, 'base64').equals(PRLD), uploads[0] && uploads[0].data);
  txt = await page.innerText('#app');
  check('card says it is waiting for the server', /Waiting for the server to make the XML/.test(txt), txt);
  await shot('fm-prld-1-sent.png');
  // the robot made the XML
  STATUS = Object.assign({}, STATUS, {stage1: {ok: true, prld_path: STATUS.prld.path, project: 'SMITH 12'}});
  await page.click('[data-go="list"]'); await page.click('[data-open="m1"]');
  await page.evaluate(() => { for(const k in prldState) delete prldState[k]; render(); });
  await page.waitForFunction(() => /XML made by Factory Door Pro/.test(document.getElementById('app').innerText));
  check('card shows the XML is on the order', true, null);
  await shot('fm-prld-2-done.png');
  // a .xml picked by mistake is refused, nothing sent
  await page.setInputFiles('#prld-in', {name: 'SMITH 12.xml', mimeType: 'text/xml', buffer: Buffer.from('<x/>')});
  await page.waitForTimeout(300);
  check('a .xml is refused', uploads.length === 1, uploads.length);
  check('no page errors', errs.length === 0, errs);
  await b.close(); srv.close();
  console.log(fails ? fails + ' FAILED' : 'ALL PASS'); process.exit(fails ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
