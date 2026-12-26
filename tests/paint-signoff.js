// Paint sign off by email (Final Measure 1.31, measurement.gidc.ca/paint,
// supabase/functions/paint-signoff, Andrew 20 Dec 2026). The tech sends the
// sign off by email from Final Measure, the homeowner chooses a colour and
// signs on the page, and the emails look like the rest of Grinyer's.
// Fake Supabase, nothing leaves the machine.
//
//   node --experimental-strip-types tests/paint-signoff.js     (SHOTS=dir saves pictures)
const { chromium, devices } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http'), os = require('os');
const ROOT = path.join(__dirname, '..');
const serve = (dir, port) => http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  if(p === '/paint') p = '/paint.html';
  const f = path.join(dir, p);
  if(!f.startsWith(dir) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : p.endsWith('.png') ? 'image/png' : 'text/html'); r.end(fs.readFileSync(f));
}).listen(port);
const fmSrv = serve(path.join(ROOT, 'final-measure'), 8751), quSrv = serve(path.join(ROOT, 'measurement-app'), 8752);
const form = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'sold-order-form.json'), 'utf8'));
form.fromJob = Object.assign({}, form.fromJob, {email: 'mary@example.com'});
const ORDER = {id:'m1', dealer_id:'G1', order_ref:'Mary Smith', customer_name:'GRINYER', status:'draft', customer_addr:'12 Elm St',
  customer_city:'Barrie', door_count:2, created_at:'2026-12-09T20:00:00Z', created_by_name:'Measurement app', form};
let fails = 0; const calls = [];
const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 700))); if(!ok) fails++; };
(async () => {
  const shots = process.env.SHOTS;
  const shotOf = page => async n => { if(shots) await page.screenshot({path: path.join(shots, n), fullPage: true}); };
  // the emails, from the function itself
  const tmp = path.join(os.tmpdir(), 'paint-signoff-fn.mts');
  fs.copyFileSync(path.join(ROOT, 'supabase/functions/paint-signoff/index.ts'), tmp);
  const fn = await import(tmp);
  const mail = fn.sendEmail({customer: 'Mary Smith', rep: 'Nick Matsias', kind: 'first', link: 'https://measurement.gidc.ca/paint#t=x', expires: 'February 18, 2027'});
  check('the email: logo, every colour with its paint code and brand, Semi Gloss, the lead time and custom colour notes',
    /grinyer-logo\.png/.test(mail.html) && ['SW 7006', 'SW 7005', 'SW 7008', 'SW 7009', 'OC-65', 'Sherwin Williams', 'Benjamin Moore', 'Semi Gloss',
      'adds to your lead time and can delay your installation', 'Custom colours are available for an extra charge. Please contact Nick Matsias'].every(t => mail.html.includes(t)), mail.text);
  const b = await chromium.launch();
  if(shots){
    const ep = await (await b.newContext({viewport: {width: 700, height: 900}, deviceScaleFactor: 2})).newPage();
    for(const [n, h] of [['email-1-send.png', mail.html],
        ['email-2-signed.png', fn.signedEmail({customer: 'Mary Smith', name: 'Mary Smith', at: 'December 21, 2026, 10:00 a.m. Eastern', ip: '99.240.1.7',
          lines: [{doors: 'Doors 1, 3', colour: 'Alabaster'}], hw: [], change: false}).html],
        ['email-3-change-order.png', fn.coEmail({customer: 'Mary Smith', jobNo: '5300', rep: 'Nick Matsias', tech: 'Kevin Tech', name: 'Mary Smith',
          at: 'January 4, 2027, 2:10 p.m. Eastern', changes: [{opening: '3', location: 'Bed 1', was: 'Alabaster', now: 'Pearly White'}], link: 'https://measurement.gidc.ca/#co=x'}).html]]){
      await ep.setContent('<!DOCTYPE html><html><body style="margin:0">' + h + '</body></html>'); await ep.waitForTimeout(300);
      await ep.screenshot({path: path.join(shots, n), fullPage: true}); }
  }

  /* ---- 1. Final Measure: Send by Email Instead ---- */
  const ctx = await b.newContext(Object.assign({}, devices['iPhone 13']));
  const page = await ctx.newPage(); const errs = []; page.on('pageerror', e => errs.push(e.message));
  await page.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const req = route.request(), u = new URL(req.url());
    const j = (x, s = 200) => route.fulfill({status: s, contentType: 'application/json', body: JSON.stringify(x)});
    if(u.pathname === '/rest/v1/profiles') return j([{name: 'Kevin Tech', role: null, measure_tech: true}]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_orders') return j([JSON.parse(JSON.stringify(ORDER))]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_order') return j(JSON.parse(JSON.stringify(ORDER)));
    if(u.pathname === '/rest/v1/rpc/gidc_fm_save'){ const x = JSON.parse(req.postData()); calls.push({save: x});
      ORDER.form.rows = ORDER.form.rows.map(r => { const y = x.p_rows[r.id]; if(!y) return r; return Object.assign({}, r, {final: y.final}, y.set || {}); });
      if(x.p_fm) ORDER.form.finalMeasure = x.p_fm; return j({saved: true, status: 'draft'}); }
    if(u.pathname === '/functions/v1/paint-signoff'){ const x = JSON.parse(req.postData()); calls.push({fn: x});
      if(x.action === 'send'){ ORDER.form.finalMeasure = Object.assign({}, ORDER.form.finalMeasure, {paintRemote: {id: 'ps1', status: 'sent', kind: 'first', sentTo: x.email, sentAt: '2026-12-20T14:00:00Z'}});
        return j({request: {id: 'ps1', kind: 'first', status: 'sent', sentTo: x.email, cc: ['sanchita@grinyer.ca'], sentAt: '2026-12-20T14:00:00Z', sentBy: 'Kevin Tech'}, cc: ['sanchita@grinyer.ca']}); }
      return j({request: null}); }
    return j([]);
  });
  await page.goto('http://localhost:8751/');
  await page.evaluate(() => localStorage.setItem('gidc:session', JSON.stringify({access_token: 'x', refresh_token: 'y', user: {id: 'u1'}})));
  await page.goto('http://localhost:8751/');
  await page.waitForSelector('[data-open="m1"]'); await page.click('[data-open="m1"]'); await page.waitForSelector('#dock');
  check('Final Measure 1.31', /Final Measure 1\.31/.test(await page.content()), null);
  await page.click('[data-go="colours"]');
  const ct = await page.innerText('#app');
  check('the sign off screen offers Send by Email Instead, Sanchita copied', /Homeowner Cannot Choose Today\?/i.test(ct) && /Send by Email Instead/.test(ct) && /Sanchita/.test(ct), ct.slice(0, 600));
  const shot = shotOf(page);
  await shot('fm-1-sign-off-screen.png');
  await page.click('[data-go="paintmail"]');
  check('the email is filled in from the job', await page.inputValue('#pmemail') === 'mary@example.com', await page.inputValue('#pmemail'));
  await shot('fm-2-send-by-email.png');
  await page.click('#dock [data-pmsend]'); await page.waitForTimeout(600);
  const send = calls.map(c => c.fn).filter(Boolean).find(c => c.action === 'send');
  check('Send asks the function with this order and the email, nothing else to mail', send && send.order_id === 'm1' && send.email === 'mary@example.com', send);
  const jt = await page.innerText('#app');
  check('the job screen says it is waiting for the homeowner', /Sent by email to mary@example\.com/.test(jt) && /Waiting for the homeowner to sign/.test(jt), jt.slice(0, 900));
  await shot('fm-3-job-waiting.png');

  /* ---- 1b. on site: picking the colour puts it on the doors, no change order ---- */
  await page.click('[data-go="colours"]');
  const g = await page.$$eval('[data-cset]', x => [...new Set(x.map(y => y.dataset.cset))]);
  await page.click('[data-cset="' + g[0] + '"][data-v="change"]'); await page.click('[data-cto="' + g[0] + '"][data-v="Alabaster"]');
  for(const k of g.slice(1)) await page.click('[data-cset="' + k + '"][data-v="ok"]');
  await page.$eval('#sig', c => c.scrollIntoView({block:'center'})); await page.waitForTimeout(200);
  const cv = await page.$('#sig'), bx = await cv.boundingBox();
  await page.mouse.move(bx.x + 30, bx.y + 60); await page.mouse.down(); await page.mouse.move(bx.x + 160, bx.y + 110, {steps: 6}); await page.mouse.up();
  await page.click('#dock [data-csave]'); await page.waitForTimeout(700);
  if(!calls.some(c => c.save)) console.log('toast:', await page.evaluate(() => (document.querySelector('.toast,#toast') || {}).textContent));
  const last = calls.map(c => c.save).filter(Boolean).pop();
  const sets = Object.values(last.p_rows).map(x => x.set.paintColour).filter(Boolean), fins = Object.values(last.p_rows).map(x => x.final);
  check('on site: the colour chosen goes onto the door lines at once, as final.paintChosen, never final.paintColour (no change order)',
    sets.includes('Alabaster') && fins.every(f => !f.paintColour) && fins.some(f => f.paintChosen === 'Alabaster'), last.p_rows);
  await page.click('[data-go="confirm"]').catch(() => {});
  await page.evaluate(() => { state.view = 'confirm'; render(); });
  check('confirm lists no change order for the colour picked on site', !/Change Order/.test(await page.innerText('#app')), (await page.innerText('#app')).slice(0, 600));
  check('no page errors in Final Measure', !errs.length, errs);

  /* ---- 2. the homeowner's page ---- */
  const hp = await (await b.newContext(Object.assign({}, devices['iPhone 13']))).newPage();
  const herrs = []; hp.on('pageerror', e => herrs.push(e.message));
  const PAINTS = fn.PAINTS; let signed = null;
  await hp.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const x = JSON.parse(route.request().postData() || '{}');
    const view = {customer: 'mary smith', address: '12 Elm St, Barrie', rep: 'Nick Matsias', kind: 'first',
      colours: [{colour: 'STD White', doors: ['1', '3'], locations: ['Foyer', 'Bed 1'], keep: false}, {colour: 'Decorators White', doors: ['5'], locations: ['Den'], keep: true}],
      hardware: [], paints: PAINTS, status: signed ? 'signed' : 'sent', expiresAt: '2027-02-18T14:00:00Z'};
    if(x.action === 'open') return route.fulfill({status: 200, contentType: 'application/json', body: JSON.stringify(view)});
    if(x.action === 'sign'){ signed = x;
      return route.fulfill({status: 200, contentType: 'application/json', body: JSON.stringify(Object.assign(view, {status: 'signed', done: true, name: x.name,
        signedAt: '2026-12-21T15:00:00Z', picks: [{doors: ['1', '3'], to: x.picks[0]}, {doors: ['5'], to: x.picks[1]}]}))}); }
    route.fulfill({status: 400, body: '{}'});
  });
  await hp.goto('http://localhost:8752/paint#t=' + 'a'.repeat(43));
  await hp.waitForSelector('#pick0');
  const ht = await hp.innerText('#main');
  check('the page: hello, each colour with its code, Semi Gloss, lead time and custom colour notes',
    /Hello Mary Smith/.test(ht) && ['SW 7006', 'SW 7005', 'SW 7008', 'SW 7009', 'OC-65', 'Semi Gloss', 'adds to your lead time and can delay your installation',
      'Custom colours are available for an extra charge. Please contact Nick Matsias'].every(t => ht.includes(t)), ht);
  const opts = await hp.$$eval('#pick0 option', o => o.map(x => x.textContent));
  check('the drop box: the five colours with code and brand, no Keep for STD White', opts.length === 6 && opts[1] === 'Extra White, SW 7006 (Sherwin Williams)' &&
    opts[5] === 'Chantilly Lace, OC-65 (Benjamin Moore)', opts);
  check('ONE drop box for all doors (Andrew 24 Dec), every door listed', !(await hp.$('#pick1')) && /One Colour for All of Your Doors/.test(ht) && /Doors 1, 3 \(Foyer, Bed 1\)/.test(ht) && /Door 5 \(Den\)/.test(ht), ht);
  check('no Keep when the doors have different colours now', !opts.some(o => /^Keep/.test(o)), opts);
  const hshot = shotOf(hp);
  await hshot('page-1-open.png');
  await hp.click('#go');
  check('nothing goes until every door has a colour', /Choose a colour for your doors/.test(await hp.innerText('#err')) && !signed, await hp.innerText('#err'));
  await hp.selectOption('#pick0', 'Alabaster');
  await hp.click('#go');
  check('then it asks for the signature', /Sign in the box/.test(await hp.innerText('#err')) && !signed, await hp.innerText('#err'));
  await hp.$eval('#sig', c => c.scrollIntoView({block:'center'})); await hp.waitForTimeout(200);
  const pc = await hp.$('#sig'); const pb = await pc.boundingBox();
  await hp.mouse.move(pb.x + 40, pb.y + 120); await hp.mouse.down(); await hp.mouse.move(pb.x + 120, pb.y + 60, {steps: 5}); await hp.mouse.move(pb.x + 220, pb.y + 130, {steps: 5}); await hp.mouse.up();
  await hp.$eval('#err', e => { e.textContent = ''; });   // a clean sample picture
  await hshot('page-2-filled.png');
  await hp.click('#go'); await hp.waitForSelector('.ok');
  check('signed: picks, name and a PNG signature sent with the link secret', signed && signed.token.length === 43 && signed.picks.join() === 'Alabaster,Alabaster' &&
    signed.name === 'Mary Smith' && /^data:image\/png;base64,/.test(signed.sig), signed && Object.assign({}, signed, {sig: (signed.sig || '').slice(0, 30)}));
  check('the thank you screen shows the colours, Semi Gloss', /Your Paint Colour Is Confirmed/.test(await hp.innerText('#main')) && /All Doors \(1, 3, 5\)\s+Alabaster, Semi Gloss/.test(await hp.innerText('#main')), await hp.innerText('#main'));
  await hshot('page-3-done.png');
  check('no page errors on the homeowner page', !herrs.length, herrs);
  /* ---- 3. a job SOLD in two colours (Andrew 24 Dec): keep them as sold, or one colour; never per door ---- */
  const hp2 = await (await b.newContext(Object.assign({}, devices['iPhone 13']))).newPage();
  const h2errs = []; hp2.on('pageerror', e => h2errs.push(e.message)); let signed2 = null;
  await hp2.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const x = JSON.parse(route.request().postData() || '{}');
    const view = {customer: 'ann lee', address: '4 Oak Ave, Guelph', rep: 'Nick Matsias', kind: 'first',
      colours: [{colour: 'Extra White', doors: ['1', '2', '3', '4', '5', '6'], locations: [], keep: false}, {colour: 'Alabaster', doors: ['7', '8'], locations: [], keep: false}],
      hardware: [], paints: PAINTS, status: 'sent', expiresAt: '2027-02-18T14:00:00Z'};
    if(x.action === 'open') return route.fulfill({status: 200, contentType: 'application/json', body: JSON.stringify(view)});
    if(x.action === 'sign'){ signed2 = x;
      return route.fulfill({status: 200, contentType: 'application/json', body: JSON.stringify(Object.assign(view, {status: 'signed', done: true, name: x.name,
        signedAt: '2026-12-24T15:00:00Z', picks: [{doors: view.colours[0].doors, to: x.picks[0]}, {doors: ['7', '8'], to: x.picks[1]}]}))}); }
    route.fulfill({status: 400, body: '{}'});
  });
  await hp2.goto('http://localhost:8752/paint#t=' + 'b'.repeat(43));
  await hp2.waitForSelector('#pick0');
  const o2 = await hp2.$$eval('#pick0 option', o => o.map(x => x.textContent));
  check('two sold colours: one drop box, the five colours plus Keep the Colours on My Order (As Sold)', !(await hp2.$('#pick1')) && o2.length === 7 && o2[6] === 'Keep the Colours on My Order (As Sold)', o2);
  await hp2.selectOption('#pick0', '__as_sold__');
  const shot2 = shotOf(hp2);
  await hp2.$eval('#sig', c => c.scrollIntoView({block:'center'})); await hp2.waitForTimeout(200);
  const pb2 = await (await hp2.$('#sig')).boundingBox();
  await hp2.mouse.move(pb2.x + 40, pb2.y + 120); await hp2.mouse.down(); await hp2.mouse.move(pb2.x + 120, pb2.y + 60, {steps: 5}); await hp2.mouse.move(pb2.x + 220, pb2.y + 130, {steps: 5}); await hp2.mouse.up();
  await shot2('page-4-two-colours.png');
  await hp2.click('#go'); await hp2.waitForSelector('.ok');
  check('as sold sends each group its own contract colour', signed2 && signed2.picks.join() === 'Extra White,Alabaster', signed2 && signed2.picks);
  check('thank you lists both colours', /Extra White, Semi Gloss/.test(await hp2.innerText('#main')) && /Alabaster, Semi Gloss/.test(await hp2.innerText('#main')), await hp2.innerText('#main'));
  await shot2('page-5-two-colours-done.png');
  check('no page errors (two colours)', !h2errs.length, h2errs);
  await b.close(); fmSrv.close(); quSrv.close(); process.exit(fails ? 1 : 0);
})();
