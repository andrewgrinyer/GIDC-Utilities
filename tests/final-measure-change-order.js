// Final Measure 1.29 (Andrew 19 Dec 2026): a colour or hardware change is a
// change order. The customer signs for the hardware too, confirming files the
// request (gidc_fm_change_order) and emails it (send-change-order), and a
// request that could not go is tried again. Fake Supabase, nothing leaves the machine.
//
//   node tests/final-measure-change-order.js      (SHOTS=dir saves pictures)
const { chromium, devices } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'final-measure');
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p);
  if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : p.endsWith('.png') ? 'image/png' : 'text/html'); r.end(fs.readFileSync(f));
}).listen(8747);
const form = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'sold-order-form.json'), 'utf8'));
const ORDER = {id:'m1', dealer_id:'G1', order_ref:'Mary Smith', customer_name:'GRINYER', status:'draft', customer_addr:'12 Elm St',
  customer_city:'Barrie', door_count:2, created_at:'2026-12-09T20:00:00Z', created_by_name:'Measurement app', form};
let fails = 0;
const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 700))); if(!ok) fails++; };
(async () => {
  const b = await chromium.launch();
  const ctx = await b.newContext(Object.assign({}, devices['iPhone 13']));
  const page = await ctx.newPage();
  const errs = []; page.on('pageerror', e => errs.push(e.message));
  const calls = []; let mailFails = 0, status = null;
  await page.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const u = new URL(route.request().url()), body = route.request().postData();
    const j = (x, s=200) => route.fulfill({status:s, contentType:'application/json', body:JSON.stringify(x)});
    if(u.pathname === '/rest/v1/profiles') return j([{name:'Kevin Tech', role:null, measure_tech:true}]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_orders') return j([JSON.parse(JSON.stringify(ORDER))]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_order') return j(JSON.parse(JSON.stringify(ORDER)));
    if(u.pathname === '/rest/v1/rpc/gidc_fm_save'){ calls.push(['save', JSON.parse(body)]); return j({saved:true, status:'draft'}); }
    if(u.pathname === '/rest/v1/rpc/gidc_fm_change_order'){ calls.push(['file', JSON.parse(body)]); return j({id:'11111111-2222-3333-4444-555555555555', created:true, status:'waiting'}); }
    if(u.pathname === '/rest/v1/rpc/gidc_fm_co_status') return j(status);
    if(u.pathname === '/functions/v1/send-change-order'){ calls.push(['mail', JSON.parse(body)]);
      if(mailFails > 0){ mailFails--; return j({error:'Resend is down'}, 502); }
      status = {id:'11111111-2222-3333-4444-555555555555', status:'waiting', created_at:'2026-12-19T19:00:00Z',
        changes:[{opening:'1', kind:'hardware', was:'Bifold Knob, Matte Black', now:'Bifold Knob, Satin Nickel'}]};
      return j({sent:true, rep:'Michael Sparaco'}); }
    if(u.pathname === '/rest/v1/rpc/gidc_prld_robot_status') return j({prld: null, stage1: null, stage2: null});
    return j([]);
  });
  await page.goto('http://localhost:8747/');
  await page.evaluate(() => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id:'u1'}})));
  await page.goto('http://localhost:8747/');
  await page.waitForSelector('[data-open="m1"]'); await page.click('[data-open="m1"]'); await page.waitForSelector('#dock');
  check('version 1.29 or later', /Final Measure 1\.(29|3\d)/.test(await page.content()), null);
  // every door counted as finished, so only the change order decides the Confirm button
  await page.evaluate(() => { window.todo = () => []; });
  // the tech changes door 1's handle finish at the house
  await page.evaluate(() => { const r = state.order.form.rows.find(x => x.opening === '1');
    r.final = Object.assign({}, r.final, {handle: 'changed', newHandle: {handleType: '', handleStyle: '', hwColour: 'Satin Nickel'}}); touch(r); });
  await page.evaluate(() => { state.view = 'confirm'; render(); });
  let html = await page.content();
  check('confirm screen lists the change order: door 1 hardware Matte Black to Satin Nickel',
    /Change Order/.test(html) && /Door 1 hardware Bifold Knob, Matte Black to Bifold Knob, Satin Nickel/.test(html), null);
  check('confirm waits for the customer signature', await page.$eval('[data-confirm]', b => b.disabled) && /The customer signs for the hardware change first/.test(html), null);
  // the customer signs: colours correct, hardware shown on the sign off
  await page.evaluate(() => { state.view = 'colours'; colStart(); render(); });
  html = await page.content();
  check('sign off screen shows the hardware change and says so in the words signed',
    /Hardware Changes/.test(html) && /Now Bifold Knob, Satin Nickel/.test(html) && /Door Colours and Hardware Above Are Correct/.test(html), null);
  if(process.env.SHOTS) await page.screenshot({path: path.join(process.env.SHOTS, 'fm-co-signoff.png'), fullPage: true});
  await page.evaluate(async () => { const c = state.col; colGroups().forEach(g => c.dec[g.colour] = {pick: 'ok'}); c.name = 'Mary Smith';
    c.sig = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=='; await colSave(); });
  const so = await page.evaluate(() => state.order.form.finalMeasure.colourSignOff);
  check('the sign off keeps the hardware signed for', so.hardware && so.hardware.length === 1 && so.hardware[0].opening === '1' && so.hardware[0].hwColour === 'Satin Nickel', so.hardware);
  await page.evaluate(() => { state.view = 'confirm'; render(); });
  html = await page.content();
  check('confirm is open once signed, and says the request goes to the office',
    !(await page.$eval('[data-confirm]', b => b.disabled)) && /Signed for by Mary Smith at the house/.test(html) && /and Send the Change Order/.test(html), null);
  if(process.env.SHOTS) await page.locator('.card', {hasText: 'Change Order'}).first().screenshot({path: path.join(process.env.SHOTS, 'fm-co-confirm.png')});
  // first try: the email fails, the request is kept on the phone
  mailFails = 1;
  await page.check('#ck'); await page.click('[data-confirm]');
  await page.waitForTimeout(800);
  check('confirming files the request for this order', calls.some(c => c[0] === 'file' && c[1].p_order === 'm1'), calls.map(c => c[0]));
  check('the email is asked for, by id only', calls.some(c => c[0] === 'mail' && c[1].kind === 'request' && c[1].id && Object.keys(c[1]).length === 2), calls.filter(c => c[0] === 'mail'));
  check('a failed email is kept on the phone', await page.evaluate(() => coIsPending('m1')), null);
  await page.evaluate(() => { state.view = 'job'; render(); });
  check('job screen says not sent yet', /Not sent yet/.test(await page.content()), null);
  // signal back: tried again and sent
  await page.evaluate(() => coRetry()); await page.waitForTimeout(800);
  check('tried again and sent; the phone lets go of it', calls.filter(c => c[0] === 'mail').length === 2 && !(await page.evaluate(() => coIsPending('m1'))), calls.map(c => c[0]));
  html = await page.content();
  check('job screen shows the change order waiting for the office', /Waiting for the office to review it/.test(html), null);
  if(process.env.SHOTS) await page.locator('.card', {hasText: 'Change Order'}).last().screenshot({path: path.join(process.env.SHOTS, 'fm-co-job.png')});
  // the tech changes the hardware again: the customer must sign again
  await page.evaluate(() => { const r = state.order.form.rows.find(x => x.opening === '1');
    r.final.newHandle = {handleType: '', handleStyle: '', hwColour: 'Aged Bronze'}; touch(r); render(); });
  html = await page.content();
  check('hardware changed after signing: the customer signs again', /since the customer signed\. The customer signs again/.test(html) && /after the customer signed/.test(await page.evaluate(() => coBlocked())), null);
  // nothing changed: no change order card on confirm
  await page.evaluate(() => { const r = state.order.form.rows.find(x => x.opening === '1'); r.final.handle = 'ok'; touch(r); state.view = 'confirm'; render(); });
  check('handle back to Correct: no change order to send', !(await page.evaluate(() => coPreview().length)) && !(await page.evaluate(() => coBlocked())), null);
  check('no page errors', !errs.length, errs);
  await b.close(); srv.close(); process.exit(fails ? 1 : 0);
})();
