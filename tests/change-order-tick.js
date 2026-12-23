// Tools 3.33, Andrew 19 Dec 2026: the change order group is a tick on the
// People screen (profiles.change_order). Administrators always can. Fake
// Supabase, nothing leaves the machine.
//   node tests/change-order-tick.js
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const ROOT = path.join(__dirname, '..');
function serve(dir, port){ return new Promise(ok => http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p.endsWith('/')) p += 'index.html';
  const f = path.join(dir, p);
  if(!fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', f.endsWith('.js') ? 'text/javascript' : 'text/html'); r.end(fs.readFileSync(f));
}).listen(port, ok)); }
const writes = [];
const ME = {id:'a1', name:'Andrew', role:'admin', dealer_role:null, active:true, email_verified_at:'x'};
let withTick = true;
const rows = () => [
  {id:'a1', name:'Andrew', email:'a@g.ca', role:'admin', dealer_role:null, dealer_id:null, active:true, measure_tech:false, change_order:false},
  {id:'s2', name:'Nick Sales', email:'n@g.ca', role:'sales', dealer_role:null, dealer_id:null, active:true, measure_tech:false, change_order:false},
  {id:'o3', name:'Ashley Office', email:'o@g.ca', role:'user', dealer_role:null, dealer_id:null, active:true, measure_tech:false, change_order:true},
].map(r => { if(!withTick) delete r.change_order; return r; });
let fails = 0; const check = (name, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok ? '' : ' ' + JSON.stringify(got))); if(!ok) fails++; };
(async () => {
  await serve(ROOT + '/tools-site', 8732);
  const b = await chromium.launch(); const page = await b.newPage({deviceScaleFactor:1, viewport:{width:1300, height:900}});
  const errs = []; page.on('pageerror', e => errs.push(e.message)); page.on('dialog', d => d.accept());
  await page.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const req = route.request(), u = new URL(req.url()), m = req.method();
    const j = (x, s=200) => route.fulfill({status:s, contentType:'application/json', body:JSON.stringify(x)});
    if(m !== 'GET') writes.push({m, path:u.pathname + u.search, body:req.postData() ? JSON.parse(req.postData()) : null});
    if(u.pathname === '/rest/v1/profiles' && m === 'GET') return j([ME]);
    if(u.pathname === '/rest/v1/portal_users') return j(rows());
    if(u.pathname === '/rest/v1/dealers') return j([{id:'D1', name:'South Florida', active:true}]);
    if(u.pathname === '/rest/v1/app_settings') return j([{value:'false'}]);
    if(u.pathname === '/rest/v1/profiles' && m === 'PATCH') return j([{id:'x'}]);
    return j([]);
  });
  await page.goto('http://localhost:8732/');
  await page.evaluate(() => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id:'a1', email:'a@g.ca'}})));
  await page.goto('http://localhost:8732/');
  await page.click('#si-people'); await page.waitForSelector('#people table');
  const heads = await page.$$eval('#people thead th', t => t.map(x => x.textContent));
  check('People has a Change Orders column after Measure Tech', heads[2] === 'Measure Tech' && heads[3] === 'Change Orders', heads);
  check('Ashley shows ticked, Nick not', await page.isChecked('input[data-cotick="o3"]') && !(await page.isChecked('input[data-cotick="s2"]')));
  check('an administrator\'s tick cannot be changed (they always can)', await page.isDisabled('input[data-cotick="a1"]'));
  await page.screenshot({path:'/tmp/shots/tools-change-order-tick.png', fullPage:true});
  await page.check('input[data-cotick="s2"]'); await page.waitForTimeout(300);
  const w = writes.filter(x => x.m === 'PATCH').pop();
  check('ticking Nick saves only change_order, his Sales stays', w && /id=eq.s2/.test(w.path) && JSON.stringify(w.body) === '{"change_order":true}', w);
  await page.uncheck('input[data-cotick="o3"]'); await page.waitForTimeout(300);
  const w2 = writes.filter(x => x.m === 'PATCH').pop();
  check('unticking Ashley saves change_order false', w2 && /id=eq.o3/.test(w2.path) && JSON.stringify(w2.body) === '{"change_order":false}', w2);
  withTick = false; await page.evaluate(() => loadPeople()); await page.waitForTimeout(300);
  const heads2 = await page.$$eval('#people thead th', t => t.map(x => x.textContent));
  check('before change-orders.sql runs there is no dead column', !heads2.includes('Change Orders'), heads2);
  check('build label Tools 3.33', /Tools 3\.33/.test(await page.textContent('.gidc-build')));
  check('no page errors', !errs.length, errs);
  await b.close(); process.exit(fails ? 1 : 0);
})();
