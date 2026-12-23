// Final Measure 1.28.1 (Andrew 19 Dec 2026): a back button on every screen, and the
// logo goes to the GIDC Tools home page. Fake Supabase, nothing leaves the machine.
//
//   node tests/final-measure-back.js      (SHOTS=dir saves pictures)
const { chromium, devices } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'final-measure');
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p);
  if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : p.endsWith('.png') ? 'image/png' : 'text/html'); r.end(fs.readFileSync(f));
}).listen(8745);
const form = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'sold-order-form.json'), 'utf8'));
const ORDER = {id:'m1', dealer_id:'G1', order_ref:'Mary Smith', customer_name:'GRINYER', status:'draft', customer_addr:'12 Elm St',
  customer_city:'Barrie', door_count:2, created_at:'2026-12-09T20:00:00Z', created_by_name:'Measurement app', form};
let fails = 0; const patches = [];
const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 700))); if(!ok) fails++; };
(async () => {
  const b = await chromium.launch();
  for(const dev of ['iPhone 13', 'iPad (gen 7) landscape']){
    const ctx = await b.newContext(Object.assign({}, devices[dev]));
    const page = await ctx.newPage(), D = dev.split(' ')[0] + ': ';
    const errs = []; page.on('pageerror', e => errs.push(e.message));
    await page.route('https://tools.gidc.ca/**', r => r.fulfill({status: 200, contentType: 'text/html', body: '<title>GIDC Tools</title>tools home'}));
    await page.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
      const req = route.request(), u = new URL(req.url());
      const j = (x, s=200) => route.fulfill({status:s, contentType:'application/json', body:JSON.stringify(x)});
      if(u.pathname === '/rest/v1/profiles') return j([{name:'Kevin Tech', role:null, measure_tech:true}]);
      if(u.pathname === '/rest/v1/rpc/gidc_fm_orders') return j([JSON.parse(JSON.stringify(ORDER))]);
      if(u.pathname === '/rest/v1/rpc/gidc_fm_order') return j(JSON.parse(JSON.stringify(ORDER)));
      if(u.pathname === '/rest/v1/rpc/gidc_prld_robot_status') return j({prld: null, stage1: null, stage2: null});
      return j([]);
    });
    const shot = async n => { if(process.env.SHOTS) await page.screenshot({path: path.join(process.env.SHOTS, dev.split(' ')[0] + '-' + n)}); };
    const back = () => page.click('#hdback .btn');
    await page.goto('http://localhost:8745/');
    await page.evaluate(() => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id:'u1'}})));
    await page.goto('http://localhost:8745/');
    await page.waitForSelector('[data-open="m1"]');
    check(D + 'logo links to the GIDC Tools home page', await page.$eval('header .brand', a => a.tagName === 'A' && a.href === 'https://tools.gidc.ca/'), null);
    check(D + 'All Jobs has Back to the Tools home page', await page.$eval('#hdback .btn', a => a.href === 'https://tools.gidc.ca/' && /Back/.test(a.textContent)), null);
    await shot('fm-back-1-list.png');
    await page.click('[data-open="m1"]'); await page.waitForSelector('#dock');
    await shot('fm-back-2-job.png');
    await page.click('#dock .primary'); await page.waitForTimeout(300);
    check(D + 'door screen has Back', /Back/.test(await page.innerText('#hdback')), null);
    await shot('fm-back-3-door.png');
    await back(); await page.waitForTimeout(200);
    check(D + 'Back from a door goes to the job', !!(await page.$('[data-plxml]')), await page.innerText('#app').then(t => t.slice(0, 200)));
    for(const v of ['confirm', 'colours']){
      await page.evaluate(v => { const b = document.createElement('button'); b.setAttribute('data-go', v); document.getElementById('app').appendChild(b); b.click(); }, v);
      await page.waitForTimeout(300);
      if(v === 'confirm') await shot('fm-back-4-confirm.png');
      const has = /Back/.test(await page.innerText('#hdback'));
      await back(); await page.waitForTimeout(200);
      check(D + v + ' screen has Back, to the job', has && !!(await page.$('[data-plxml]')), null);
    }
    await back(); await page.waitForSelector('[data-open="m1"]');
    check(D + 'Back from the job goes to All Jobs', true, null);
    await Promise.all([page.waitForURL('https://tools.gidc.ca/'), back()]);
    check(D + 'Back on All Jobs opens the Tools home page', /tools home/.test(await page.content()), null);
    check(D + 'no page errors', !errs.length, errs);
    await ctx.close();
  }
  await b.close(); srv.close(); process.exit(fails ? 1 : 0);
})();
