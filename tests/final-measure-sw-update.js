// Final Measure 1.28.3 (Andrew 19 Dec 2026): his iPad kept showing "Can't find variable
// DecompressionStream" after 1.28.1 went live, because the phone's saved copy (service
// worker, scripts served from its store first) still handed out the old prld-convert.js.
// Here a browser without CompressionStream / DecompressionStream (like that iPad) first
// runs live 1.28 (commit d336798, no fflate), then the site changes to this build: ONE
// reload must give a working Save Proliner File (PRLD). Fake Supabase.
//
//   node tests/final-measure-sw-update.js
const { chromium, devices } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http'), cp = require('child_process'), os = require('os');
const NEW = path.join(__dirname, '..', 'final-measure');
const OLD = fs.mkdtempSync(path.join(os.tmpdir(), 'fm-old-'));
cp.execSync('git archive d336798 final-measure | tar x -C "' + OLD + '"', {cwd: path.join(__dirname, '..')});
let DIR = path.join(OLD, 'final-measure');
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p);
  if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Cache-Control', 'no-cache');
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : p.endsWith('.png') ? 'image/png' : p.endsWith('.webmanifest') ? 'application/manifest+json' : 'text/html'); r.end(fs.readFileSync(f));
}).listen(8747);
const form = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'sold-order-form.json'), 'utf8'));
const ORDER = {id:'m1', dealer_id:'G1', order_ref:'Mary Smith', customer_name:'GRINYER', status:'draft', customer_addr:'12 Elm St',
  customer_city:'Barrie', door_count:2, created_at:'2026-12-09T20:00:00Z', created_by_name:'Measurement app', form};
let fails = 0;
const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 700))); if(!ok) fails++; };
(async () => {
  const b = await chromium.launch();
  const ctx = await b.newContext(Object.assign({}, devices['iPad (gen 7) landscape'], {acceptDownloads: true}));
  await ctx.addInitScript(() => { delete self.CompressionStream; delete self.DecompressionStream; });
  await ctx.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const u = new URL(route.request().url());
    const j = (x, s=200) => route.fulfill({status:s, contentType:'application/json', body:JSON.stringify(x)});
    if(u.pathname === '/rest/v1/profiles') return j([{name:'Kevin Tech', role:null, measure_tech:true}]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_orders') return j([JSON.parse(JSON.stringify(ORDER))]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_order') return j(JSON.parse(JSON.stringify(ORDER)));
    if(u.pathname === '/rest/v1/rpc/gidc_prld_robot_status') return j({prld: null, stage1: null, stage2: null});
    return j([]);
  });
  const page = await ctx.newPage();
  const errs = []; page.on('pageerror', e => errs.push(e.message));
  await page.goto('http://localhost:8747/');
  await page.evaluate(() => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id:'u1'}})));
  await page.goto('http://localhost:8747/');
  // the app registers its service worker only on https; here by hand. The new build will not
  // register again on http, so the OLD worker stays in charge: the worst case, as on that iPad
  await page.evaluate(() => navigator.serviceWorker.register('sw.js'));
  await page.waitForFunction(() => navigator.serviceWorker.controller, null, {timeout: 15000});
  await page.reload();
  await page.waitForSelector('[data-open="m1"]');
  check('old 1.28 running under its service worker, no streams', /Final Measure 1\.28 /.test(await page.content()) &&
    await page.evaluate(() => typeof DecompressionStream === 'undefined'), null);
  DIR = NEW;                                                   // the new build goes live
  await page.reload(); await page.waitForSelector('[data-open="m1"]');
  const V = /const VERSION = '([^']*)'/.exec(fs.readFileSync(path.join(NEW, 'index.html'), 'utf8'))[1];
  check('one reload: new version on screen (' + V + ')', (await page.content()).includes(V), null);
  check('one reload: fflate and the new converter loaded', await page.evaluate(() => !!(window.fflate && window.PrldConvert)), null);
  await page.click('[data-open="m1"]'); await page.waitForSelector('[data-plprld]');
  const toasts = [];
  page.on('console', () => {});
  const [dl] = await Promise.all([page.waitForEvent('download', {timeout: 10000}).catch(() => null), page.click('[data-plprld]')]);
  const t = await page.evaluate(() => (document.querySelector('.toast, #toast') || {}).textContent || '');
  let ok = false; if(dl){ const buf = fs.readFileSync(await dl.path()); ok = buf.length > 100 && buf[0] === 0x5f && buf[1] === 0x3b; }
  check('Save Proliner File (PRLD) works on the first reload (' + (dl ? dl.suggestedFilename() : 'no file') + ')', ok, t);
  check('no page errors', !errs.length, errs);
  await b.close(); srv.close(); fs.rmSync(OLD, {recursive: true, force: true}); process.exit(fails ? 1 : 0);
})();
