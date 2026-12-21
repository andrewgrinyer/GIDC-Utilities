// Masonite dealer prices show S/O (portal 2.44, Andrew 20 Dec 2026),
// against a fake Supabase. Nothing leaves the machine.
//
//   node tests/masonite-special-order.js
//
// A Masonite row ticked special_order keeps its figure on the price list but
// prices as S/O: the line has no unit price, the estimate leaves it out and
// says so, and no "price list has nothing for" warning appears. A Lynden
// line on the same order still prices. Then the same with an older
// database that has no special_order column: the list still loads.
// SHOT=prefix saves a picture of the order screen.

const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const ROOT = path.join(__dirname, '..');
http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p.endsWith('/')) p += 'index.html';
  const f = path.join(ROOT, 'dealer-portal', p);
  if(!fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', 'text/html'); r.end(fs.readFileSync(f));
}).listen(8719);

const row = (id, style, product, qty) => ({id, location:'Bed ' + id, qty, productType:product,
  doorType:'Single Swing', doorStyle:style, height:80, width:30, paintColour:'Extra White', reRail:'NO', reStile:'NO'});
const ORDER = {id:'o1', dealer_id:'D1', order_ref:'Test', customer_name:'SFD', status:'draft', door_count:3,
  panel_count:0, created_at:'2026-12-20', files:[], form:{rows:[
    row('a', 'Lincoln Park', '1.375 Hollow', 2), row('b', 'Kingston', '1.375 Hollow', 1)]}};
const PRICES = [
  {style:'Kingston', size_key:"6'8|Hollow", price:197.39, special_order:false},
  {style:'Kingston', size_key:"6'8|Solid", price:274.49, special_order:false},
  {style:'lincoln Park', size_key:"6'8|Hollow", price:133.26, special_order:true},
  {style:'lincoln Park', size_key:"6'8|Solid", price:244.89, special_order:true}];
const EXTRAS = [{key:'reRail', amount:20}];
const ME = {id:'a1', name:'Admin', role:'admin', active:true, email_verified_at:'2026-10-01'};

async function run(b, oldDb){
  const page = await b.newPage(); await page.setViewportSize({width:1400, height:1000});
  const errs = []; page.on('pageerror', e => errs.push(e.message));
  await page.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const q = route.request(), u = new URL(q.url());
    const j = (x, st) => route.fulfill({status:st || 200, contentType:'application/json', body:JSON.stringify(x)});
    switch(u.pathname){
      case '/auth/v1/user': return j({id:ME.id});
      case '/rest/v1/profiles': return j([ME]);
      case '/rest/v1/dealers': return j([{id:'D1', name:'South Florida', slug:'SFD', active:true}]);
      case '/rest/v1/dealer_orders': return j([ORDER]);
      case '/rest/v1/wholesale_prices':
        if(oldDb && u.search.includes('special_order'))
          return j({message:'column wholesale_prices.special_order does not exist'}, 400);
        return j(oldDb ? PRICES.map(p => ({style:p.style, size_key:p.size_key, price:p.price})) : PRICES);
      case '/rest/v1/wholesale_extras': return j(EXTRAS);
      case '/rest/v1/wholesale_style_alias': return j([]);
    }
    return j([]);
  });
  await page.goto('http://localhost:8719/');
  await page.evaluate(id => localStorage.setItem('gidc:session', JSON.stringify(
    {access_token:'x', refresh_token:'y', user:{id, email:'a@gidc.ca'}})), ME.id);
  await page.goto('http://localhost:8719/'); await page.waitForSelector('tr[data-open]');
  await page.waitForFunction(() => state.pl && state.pl.ok);
  const out = await page.evaluate(o => {
    const rows = o.form.rows;
    return {build: BUILD,
      lincoln: linePrice(rows[0]), kingston: linePrice(rows[1]), order: orderPrice(rows),
      lincolnPriced: pricedStyle('Lincoln Park'), money: money(linePrice(rows[0]).total)};
  }, ORDER);
  await page.click('tr[data-open]');
  await page.waitForTimeout(600);
  const text = await page.evaluate(() => document.body.innerText);
  out.soNote = /priced S\/O, so it is not in the estimate/.test(text);
  out.nothingWarning = /price list has nothing for/i.test(text);
  if(process.env.SHOT && !oldDb) await page.screenshot({path: process.env.SHOT + '-order.png'});
  out.errors = errs;
  await page.close();
  return out;
}

(async () => {
  const b = await chromium.launch();
  const now = await run(b, false), old = await run(b, true);
  await b.close();
  const fails = [];
  const want = (ok, what) => { console.log((ok ? 'ok   ' : 'FAIL ') + what); if(!ok) fails.push(what); };
  console.log('build:', now.build);
  want(now.lincoln.unit === null && now.lincoln.so, 'Lincoln Park (special order) has no unit price, is S/O');
  want(now.money === 'S/O', 'Lincoln Park line total shows S/O');
  want(now.kingston.unit === 197.39, 'Kingston (Lynden) still prices at 197.39');
  want(now.order.so === 1 && Math.abs(now.order.total - 197.39) < 0.001, 'estimate leaves the Masonite line out: ' + now.order.total);
  want(now.lincolnPriced === true, 'Lincoln Park still counts as a style the list holds (no amber warning rule)');
  want(now.soNote, 'order screen says 1 line priced S/O');
  want(!now.nothingWarning, 'no "price list has nothing for" warning');
  want(old.lincoln.unit === 133.26 && old.kingston.unit === 197.39, 'older database without the column: list loads the old way');
  console.log('ERRORS:', JSON.stringify(now.errors.concat(old.errors)));
  process.exit(fails.length || now.errors.length || old.errors.length ? 1 : 0);
})();
