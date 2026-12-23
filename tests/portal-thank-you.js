// Dealer portal 2.50 (Andrew 21 Dec 2026): after an order is submitted the
// dealer sees a Thank You For Your Order screen, then returns to the main
// order screen (button, Escape, or after 12 seconds). An admin's Accept the
// Order shows a writing screen, then Order Written To Access, then the list;
// a refused write stays on the order. Fake Supabase, nothing
// leaves the machine.
//
//   node tests/portal-thank-you.js      (SHOTS=dir saves pictures)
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
const ORDER = {id:UUID, dealer_id:'D2', order_ref:'Clark', customer_name:'CLE', status:'draft',
  customer_addr:'123 Main St', customer_city:'Elyria', door_count:form.rows.length, panel_count:3,
  created_at:'2026-12-21T20:00:00Z', created_by_name:'Dealer', files:[], form};
const ME = {id:'d1', name:'Dealer', role:null, dealer_role:'dealer', dealer_id:'D2', active:true, email_verified_at:'2026-10-01'};
let fails = 0, emailOk = true, asAdmin = false, job = null;
const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 600))); if(!ok) fails++; };

(async () => {
  const b = await chromium.launch();
  const ctx = await b.newContext({viewport:{width:1400, height:950}});
  const page = await ctx.newPage();
  const errs = []; page.on('pageerror', e => errs.push(e.message));
  page.on('dialog', d => d.accept());
  await ctx.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const req = route.request(), u = new URL(req.url()), m = req.method();
    const j = (x, s=200) => route.fulfill({status:s, contentType:'application/json', body:JSON.stringify(x)});
    if(u.pathname === '/rest/v1/profiles') return j([asAdmin ? Object.assign({}, ME, {role:'admin', dealer_role:null}) : ME]);
    if(u.pathname === '/rest/v1/access_write_jobs') return j(job ? [job] : []);
    if(u.pathname === '/rest/v1/dealers') return j([{id:'D2', name:'Savs Services', slug:'cle', active:true}]);
    if(u.pathname === '/rest/v1/dealer_orders' && m === 'GET') return j([ORDER]);
    if(u.pathname === '/rest/v1/dealer_orders' && m === 'PATCH'){
      Object.assign(ORDER, JSON.parse(req.postData() || '{}')); return j([ORDER]); }
    if(u.pathname === '/functions/v1/send-order') return emailOk ? j({ok:true}) : j({error:'mail down'}, 500);
    if(u.pathname.startsWith('/storage/')) return j({Key:'x'});
    if(u.pathname === '/auth/v1/user') return j({id:ME.id});
    return j([]);
  });
  const sess = JSON.stringify({access_token:'x', refresh_token:'y', user:{id:ME.id, email:'d@cle.ca'}});
  await page.goto('http://localhost:8763/robots.txt');
  await page.evaluate(s => localStorage.setItem('gidc:session', s), sess);

  async function submitOnce(){
    ORDER.status = 'draft';
    await page.goto('http://localhost:8763/');
    await page.waitForSelector('tr[data-open]', {timeout:8000});
    await page.click('tr[data-open="' + UUID + '"] td:nth-child(2)'); await page.waitForSelector('#app .cards');
    await page.click('[data-submit]');
    await page.waitForSelector('#thanks.show', {timeout:8000});
    await page.waitForTimeout(700);
  }

  await submitOnce();
  const t = await page.innerText('#thanks');
  check('thank you screen shows', /Thank You For Your Order/.test(t) && /CLE Clark/.test(t), t);
  check('no email warning when the email went', !/did not go/.test(t), t);
  check('main order list is behind it', await page.$('tr[data-open]') !== null, null);
  if(process.env.SHOTS) await page.screenshot({path: path.join(process.env.SHOTS, 'thank-you.png')});
  await page.click('[data-thanks-close]');
  check('button returns to the order list', !(await page.isVisible('#thanks')) && await page.isVisible('tr[data-open]'), null);

  emailOk = false;
  await submitOnce();
  const t2 = await page.innerText('#thanks');
  check('email failure says so on the thank you', /did not go/.test(t2), t2);
  if(process.env.SHOTS) await page.screenshot({path: path.join(process.env.SHOTS, 'thank-you-email-failed.png')});
  await page.keyboard.press('Escape');
  check('Escape returns to the order list', !(await page.isVisible('#thanks')), null);
  const list = await page.innerText('#app');
  check('email warning still on the list', /email did not go/i.test(list), list.slice(0, 500));

  emailOk = true;
  await submitOnce();
  await page.evaluate(() => { clearTimeout(thanksT); thanksT = setTimeout(hideThanks, 50); });
  await page.waitForTimeout(300);
  check('closes on its own', !(await page.isVisible('#thanks')), null);

  // admin: Accept the Order written into Access
  asAdmin = true; ORDER.status = 'under_review';
  await page.goto('http://localhost:8763/');
  await page.waitForSelector('tr[data-open]', {timeout:8000});
  await page.click('tr[data-open="' + UUID + '"] td:nth-child(2)'); await page.waitForSelector('#app .cards');
  job = {id:5, kind:'new', status:'queued', message:null, result:null};
  await page.evaluate(() => { const o = state.order; awWriting(o, false); awPoll(o.id, j => awWritten(o, j, false)); });
  await page.waitForTimeout(500);
  const w = await page.innerText('#thanks');
  check('writing screen while the server works', /Writing The Order Into Access/.test(w) && !(await page.$('[data-thanks-close]')), w);
  await page.keyboard.press('Escape');
  check('writing screen cannot be closed', await page.isVisible('#thanks'), null);
  job = {id:5, kind:'new', status:'written', message:'ok', result:{order_id:77, order_no:'5310', target:'live'}};
  await page.waitForSelector('text=Order Written To Access', {timeout:9000});
  await page.waitForTimeout(600);
  const w2 = await page.innerText('#thanks');
  check('Order Written To Access with the job number', /Access Job 5310/.test(w2) && !/TEST/.test(w2), w2);
  if(process.env.SHOTS) await page.screenshot({path: path.join(process.env.SHOTS, 'written-to-access.png')});
  await page.click('[data-thanks-close]'); await page.waitForTimeout(400);
  check('back to the main order screen', await page.isVisible('tr[data-open]') && !(await page.isVisible('#thanks')), null);

  // a refused write stays on the order
  await page.click('tr[data-open="' + UUID + '"] td:nth-child(2)'); await page.waitForSelector('#app .cards');
  job = {id:6, kind:'new', status:'queued'};
  await page.evaluate(() => { const o = state.order; awWriting(o, false); awPoll(o.id, j => awWritten(o, j, false)); });
  job = {id:6, kind:'new', status:'refused', message:'Access job already has 3 door lines', result:null};
  await page.waitForSelector('text=Not Written To Access', {timeout:9000});
  if(process.env.SHOTS) await page.screenshot({path: path.join(process.env.SHOTS, 'not-written.png')});
  await page.click('[data-thanks-close]'); await page.waitForTimeout(300);
  check('refused write closes back onto the order', await page.isVisible('#app .cards'), null);

  check('no page errors', !errs.length, errs);
  await b.close(); srv.close(); process.exit(fails ? 1 : 0);
})();
