// Final Measure 1.27 (Andrew 16 Dec 2026): closet organizer final measurement.
// Each closet on the Quotation Utility job, its plan view with a box on every
// wall for the length and one for the height, the rep's windows, obstructions
// and notes; laser readings go in and move on by themselves; saved only on
// the portal order (finalMeasure.closets), the job is only read.
// Fake Supabase, nothing leaves the machine.
//
//   node tests/final-measure-closets.js      (SHOTS=dir saves pictures)
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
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
  customer_city:'Barrie', door_count:form.rows.length, created_at:'2026-12-09T20:00:00Z', created_by_name:'Measurement app', form};
const JOB = {closets:[
  {id:'c1', number:1, location:'Master Clst 1', shape:'reach', dims:{A:'24', B:'26', C:'96', D:'26', E:'24'}, ceiling:'96',
   marks:[{id:'m', type:'Window', wall:'C', from:'30', size:'36', off:'40', tall:'48'}], note:'Bulkhead over the door side'},
  {id:'c2', number:2, location:'Bed 1 Clst', shape:'walk', dims:{}, ceiling:''}]};
let fails = 0, saves = [], jobWrites = 0;
const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 700))); if(!ok) fails++; };
(async () => {
  const b = await chromium.launch();
  const ctx = await b.newContext({viewport:{width:1024, height:694}, deviceScaleFactor:2, hasTouch:true, isMobile:true});
  const page = await ctx.newPage();
  const errs = []; page.on('pageerror', e => errs.push(e.message));
  await page.route('https://baakegbtuygtldksmant.supabase.co/**', route => {
    const u = new URL(route.request().url()), m = route.request().method();
    const j = x => route.fulfill({status:200, contentType:'application/json', body:JSON.stringify(x)});
    if(u.pathname === '/rest/v1/jobs'){ if(m !== 'GET') jobWrites++; return j([{data: JOB}]); }
    if(u.pathname === '/rest/v1/profiles') return j([{name:'Kevin Tech', role:null, measure_tech:true}]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_orders') return j([ORDER]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_order') return j(ORDER);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_save'){ saves.push(JSON.parse(route.request().postData())); return j({saved:true, status:'draft'}); }
    return j([]);
  });
  await page.goto('http://localhost:8743/');
  await page.evaluate(() => { localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id:'u1'}})); localStorage.setItem('fm:kb', '1'); });
  await page.goto('http://localhost:8743/');
  await page.waitForSelector('[data-open="m1"]'); await page.click('[data-open="m1"]');
  await page.waitForSelector('[data-closet="0"]');
  check('job screen lists the closets', (await page.$$('[data-closet]')).length >= 2 && /closets/i.test(await page.innerText('#app')), await page.innerText('#app'));
  await page.click('[data-closet="0"]'); await page.waitForSelector('.plan');
  const boxes = await page.$$eval('.plan [data-padof]', b => b.map(x => x.dataset.padof));
  check('reach in: a length box on all 5 walls and a height box on each', boxes.join() === 'cl:A,clh:A,cl:B,clh:B,cl:C,clh:C,cl:D,clh:D,cl:E,clh:E', boxes);
  let t = await page.innerText('#app');
  check('sold sizes shown small, rep\'s window and note shown (full drawing)', /sold 96"/.test(t) && /1\. Window on wall C: from corner 30", width 36", off floor 40", height 48"/.test(t) && /Bulkhead over the door side/.test(t), t.slice(0, 1500));
  check('laser: wall A length flashes first', await page.$eval('.kbon', e => e.dataset.padof) === 'cl:A' && /1 of 10: Wall A length/.test(await page.innerText('#kbwhat')), await page.innerText('#kbwhat'));
  if(process.env.SHOTS) await page.screenshot({path:path.join(process.env.SHOTS, 'closet-start.png')});
  const send = async v => { await page.focus('#kbin'); await page.keyboard.type(v); await page.keyboard.press('Enter'); await page.waitForTimeout(120); };
  for(const v of ['24.125', '26', '96 1/4', '26', '24']) await send(v);
  check('after the 5 lengths: wall A height flashes (6 of 10)', await page.$eval('.kbon', e => e.dataset.padof) === 'clh:A' && /6 of 10: Wall A height/.test(await page.innerText('#kbwhat')), await page.innerText('#kbwhat'));
  for(const v of ['96', '95.75', '96', '96 1/8', '2438 mm']) await send(v);
  const f = await page.evaluate(() => state.order.form.finalMeasure.closets.c1);
  check('saved on the order: lengths, heights, lowest height as the ceiling, the drawing with it', f.dims.A === '24.125' && f.dims.C === '96.25' && f.heights.B === '95.75' && f.heights.E === '96' && f.ceiling === '95.75' && f.shape === 'reach' && f.marks.length === 1, f);
  check('all 10 measured, closet done', /This closet is done/.test(await page.innerText('#app')) && /All measured/.test(await page.innerText('#kbwhat')), await page.innerText('#app'));
  t = await page.innerText('#app');
  check('changes listed: wall A length 24" to 24 1/8", wall B height 96" to 95 3/4"', /Wall A length 24" to 24 1\/8"/.test(t) && /Wall B height 96" to 95 3\/4"/.test(t), t.slice(0, 2000));
  check('within 1/2" of the drawing: no flag', !(await page.$('.plan .padbox.off')) && !/off the drawing, check it/.test(t), null);
  await page.click('.plan [data-padof="cl:E"]'); await page.waitForTimeout(100); await send('24 5/8');
  t = await page.innerText('#app');
  check('wall E 24 5/8 against 24 on the drawing: red box and flag (more than 1/2")', await page.$eval('[data-padof="cl:E"]', e => e.classList.contains('off')) && /Wall E length 24 5\/8" against 24" on the drawing \(\+0\.625"\)\. More than 1\/2" off the drawing/.test(t), t.slice(0, 2500));
  if(process.env.SHOTS) await page.screenshot({path:path.join(process.env.SHOTS, 'closet-done.png')});
  await page.click('#dock .primary');   // Next closet
  await page.waitForTimeout(150);
  check('walk in: door opening has a length, no height', await page.$$eval('.plan [data-padof]', b => b.map(x => x.dataset.padof).join()) === 'cl:A,clh:A,cl:B,clh:B,cl:C,clh:C,cl:D,clh:D,cl:E,clh:E,cl:Door', null);
  await page.click('.plan [data-padof="clh:C"]'); await page.waitForTimeout(150);
  check('order kept: tapping a later box points to 1 of 11', /Follow the order: next is 1 of 11: Wall A length/.test(await page.innerText('body')) && await page.$eval('.kbon', e => e.dataset.padof) === 'cl:A', null);
  // laser off: a tap opens the number pad, titled, and the next wall's pad opens by itself
  await page.click('#kbt'); await page.waitForTimeout(100);
  await page.click('.plan [data-padof="cl:A"]'); await page.waitForSelector('#pad');
  const head = await page.innerText('#pad .pad-head b');
  for(const k of ['3', '0']) await page.click('#pad [data-pk="' + k + '"]'); await page.click('#pad [data-pk="done"]');
  await page.waitForTimeout(200);
  const head2 = (await page.$('#pad')) ? await page.innerText('#pad .pad-head b') : '';
  check('laser off: number pad "Wall A length, 1 of 11", then wall B opens by itself', head === 'Wall A length, 1 of 11' && head2 === 'Wall B length, 2 of 11', [head, head2]);
  if(await page.$('#pad')) await page.click('#pad [data-pk="cancel"]');
  await page.click('#dock .primary');   // Done, back to the job
  await page.waitForSelector('[data-go="confirm"]');
  await page.click('.card [data-go="confirm"]'); await page.waitForTimeout(200);
  t = await page.innerText('#app');
  check('Review and Confirm shows every closet drawing with its changes and the flag', /Wall E length 24 5\/8" against 24"/.test(t) && (await page.$$('#app .plan')).length === 2 && /Closet 1, Master Clst 1/.test(t) && /Wall A length 24" to 24 1\/8"/.test(t) && !(await page.$('#app .plan [data-padof]')), t.slice(-1500));
  if(process.env.SHOTS) await page.screenshot({path:path.join(process.env.SHOTS, 'closet-review.png'), fullPage:true});
  await page.waitForTimeout(1800);
  const last = saves[saves.length - 1] || {};
  check('saved to the portal order (finalMeasure.closets)', !!(last.p_fm && last.p_fm.closets && last.p_fm.closets.c1 && last.p_fm.closets.c2), Object.keys(last.p_fm || {}));
  check('the job is only read, never written', jobWrites === 0, jobWrites);
  check('no page errors', !errs.length, errs);
  await b.close(); srv.close();
  console.log(fails ? fails + ' FAILED' : 'ALL PASS'); process.exit(fails ? 1 : 0);
})();
