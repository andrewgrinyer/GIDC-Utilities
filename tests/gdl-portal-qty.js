// Quotation Utility 2.99.22 (Andrew 20 Dec): a GDL set goes to the dealer
// portal with the quantity Access holds (ByPass = panels, BiFold = leaves),
// while the contract workbook keeps 1 (priced per set).
//
//   node tests/gdl-portal-qty.js
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'measurement-app');
const server = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p);
  if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  let body = fs.readFileSync(f);
  if(p === '/index.html') body = body.toString('utf8')
    .replace("supabaseUrl: 'https://baakegbtuygtldksmant.supabase.co'", "supabaseUrl: ''");
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : 'text/html');
  r.end(body);
});
let fails = 0;
const check = (name, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 800))); if(!ok) fails++; };
(async () => {
  await new Promise(ok => server.listen(0, ok));
  const url = 'http://127.0.0.1:' + server.address().port + '/';
  const browser = await chromium.launch();
  const page = await browser.newPage({viewport:{width:1280, height:900}});
  const errors = []; page.on('pageerror', e => errors.push(String(e)));
  await page.goto(url); await page.waitForTimeout(300);
  const r = await page.evaluate(async () => {
    state.me = {name:'admin', role:'admin'};
    const j = newJob(); Object.assign(j, {customer:'GDL Test', salesRep:'Andrew Grinyer', leadTime:'8-10 Weeks',
      docType:'Sales Contract - Cash Web Pricing'}); j.inHome = false; j.openings = [];
    const add = (n, type, style, W, qty, over) => { const op = newOpening(n, null, j);
      Object.assign(op, {location:'Room ' + n, existingType:'Bypass', openW:String(W), openH:'81', cond:'Jamb'});
      Object.assign(op.options[0].v, {productType:'GDL', doorType:type, doorStyle:style, install:'YES', frameColour:'Black', insertColour:'Frosted Glass'});
      applyQtyRule(op); if(qty){ op.qty = qty; } if(over) op.qtyOverride = true; j.openings.push(op); return op; };
    add(1, 'GDL ByPass', 'Glissade Square Style 4', 60);
    add(2, 'GDL ByPass', 'Glissade Square Style 4', 96, 3);
    add(3, 'GDL ByPass', 'Glissade Square Style 4', 150);
    add(4, 'GDL BiFold', 'Glissade Bifold Style 1', 30);
    add(5, 'GDL BiFold', 'Glissade Bifold Style 1', 60);
    add(6, 'GDL BiFold', 'Glissade Bifold Style 1', 30, 2, true);
    state.job = j; state.view = 'job';
    const lines = portalLines(j);
    return {qty: lines.map(l => l.qty), prod: lines.map(l => l.productType), type: lines.map(l => l.doorType), jobQty: j.openings.map(o => o.qty)};
  });
  check('ByPass sends the panels (2, 3, 4)', JSON.stringify(r.qty.slice(0, 3)) === '[2,3,4]', r);
  check('BiFold sends the leaves (1 up to 36, 2 above; a hand set 2 stays 2)', JSON.stringify(r.qty.slice(3)) === '[1,2,2]', r);
  check('product and door type travel', r.prod.every(p => p === 'GDL') && r.type[0] === 'GDL ByPass' && r.type[3] === 'GDL BiFold', r);
  check('no page errors', errors.length === 0, errors);
  await browser.close(); server.close();
  console.log(fails ? fails + ' FAILED' : 'ALL PASSED');
  process.exit(fails ? 1 : 0);
})();
