// Measurement app 2.99.1: Send to Dealer Portal shows for an administrator on
// any job Access has sold (an order status such as Templating Booked, with or
// without a job number), folded customer line or open, and never for a rep or
// an unsold estimate. Supabase answered by a stub; nothing leaves the machine.
//   node tests/send-to-portal-button.js
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'measurement-app');
const srv = http.createServer((q, r) => { let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p); if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : 'text/html'); r.end(fs.readFileSync(f)); }).listen(8751);
let fails = 0; const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got))); if(!ok) fails++; };
(async () => {
  const b = await chromium.launch(), page = await b.newPage();
  const errs = []; page.on('pageerror', e => errs.push(e.message));
  await page.route('https://baakegbtuygtldksmant.supabase.co/**', r => r.fulfill({status:200, contentType:'application/json', body:'[]'}));
  await page.goto('http://localhost:8751/'); await page.waitForTimeout(300);
  const see = (role, acc, fold) => page.evaluate(([role, acc, fold]) => {
    state.me = {name:'x', role};
    const j = newJob(); j.customer = 'Sold Test'; state.job = j; state.jobs = [Object.assign({id:j.id}, acc)];
    state.custOpen = fold ? false : true; state.view = 'job'; render();
    return !!document.querySelector('[data-toportal]');
  }, [role, acc, fold]);
  const templ = {accEst:5123, accStatus:'Templating Booked', accSort:1003, accNo:''};
  check('admin, Templating Booked, no job number, folded line', await see('admin', templ, true), null);
  check('admin, Order Sent with job number, open card', await see('admin', {accEst:5124, accStatus:'Order Sent', accSort:1004, accNo:'9001'}, false), null);
  check('not on an unsold estimate', !(await see('admin', {accEst:5125, accStatus:'Initial Visit Booked', accSort:1, accNo:''}, true)), null);
  check('not for a sales rep', !(await see('sales', templ, true)), null);
  check('no page errors', !errs.length, errs);
  await b.close(); srv.close(); process.exit(fails ? 1 : 0);
})();
