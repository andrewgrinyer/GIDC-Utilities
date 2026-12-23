// Masonite dealer prices show S/O (portal 2.44, Andrew 20 Dec 2026), and
// 22 x 6/8 mirror doors (portal 2.52, Andrew 21 Dec 2026),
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
    row('a', 'Lincoln Park', '1.375 Hollow', 2), row('b', 'Kingston', '1.375 Hollow', 1),
    Object.assign(row('c', '1 Lite Mirror', '1.375 Solid', 1), {width:22}),
    Object.assign(row('d', '1 Lite Mirror', '1.375 Solid', 1), {width:24}),
    Object.assign(row('e', '1 Lite Mirror', '1.375 Solid', 1), {width:22, height:84})]}};
const PRICES = [
  {style:'Kingston', size_key:"6'8|Hollow", price:197.39, special_order:false},
  {style:'Kingston', size_key:"6'8|Solid", price:274.49, special_order:false},
  {style:'lincoln Park', size_key:"6'8|Hollow", price:133.26, special_order:true},
  {style:'lincoln Park', size_key:"6'8|Solid", price:244.89, special_order:true},
  {style:'1-sided Mirror', size_key:"6'8|Solid", price:432.55, special_order:false, so_widths:[22]},
  {style:'1-sided Mirror', size_key:"7/0|Solid", price:479.09, special_order:false, so_widths:null}];
const EXTRAS = [{key:'reRail', amount:20}];
const ME = {id:'a1', name:'Admin', role:'admin', active:true, email_verified_at:'2026-10-01'};

async function run(b, oldDb, midDb){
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
        if(midDb && u.search.includes('so_widths'))
          return j({message:'column wholesale_prices.so_widths does not exist'}, 400);
        return j(oldDb ? PRICES.map(p => ({style:p.style, size_key:p.size_key, price:p.price}))
               : midDb ? PRICES.map(p => ({style:p.style, size_key:p.size_key, price:p.price, special_order:p.special_order}))
               : PRICES);
      case '/rest/v1/wholesale_extras': return j(EXTRAS);
      case '/rest/v1/wholesale_style_alias': return j([{order_style:'1 Lite Mirror', price_style:'1-sided Mirror'}]);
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
      lincoln: linePrice(rows[0]), kingston: linePrice(rows[1]), order: orderPrice(rows.slice(0, 2)),
      m22: unitPrice(rows[2]), m24: unitPrice(rows[3]), m22tall: unitPrice(rows[4]),
      lincolnPriced: pricedStyle('Lincoln Park'), money: money(linePrice(rows[0]).total)};
  }, ORDER);
  await page.click('tr[data-open]');
  await page.waitForTimeout(600);
  const text = await page.evaluate(() => document.body.innerText);
  out.soNote = /2 lines priced S\/O, so they are not in the estimate/.test(text);
  out.nothingWarning = /price list has nothing for/i.test(text);
  if(process.env.SHOT && !oldDb) await page.screenshot({path: process.env.SHOT + '-order.png'});
  out.errors = errs;
  await page.close();
  return out;
}

(async () => {
  const b = await chromium.launch();
  const now = await run(b, false), old = await run(b, true), mid = await run(b, false, true);
  await b.close();
  const fails = [];
  const want = (ok, what) => { console.log((ok ? 'ok   ' : 'FAIL ') + what); if(!ok) fails.push(what); };
  console.log('build:', now.build);
  want(now.lincoln.unit === null && now.lincoln.so, 'Lincoln Park (special order) has no unit price, is S/O');
  want(now.money === 'S/O', 'Lincoln Park line total shows S/O');
  want(now.kingston.unit === 197.39, 'Kingston (Lynden) still prices at 197.39');
  want(now.order.so === 1 && Math.abs(now.order.total - 197.39) < 0.001, 'estimate leaves the Masonite line out: ' + now.order.total);
  want(now.lincolnPriced === true, 'Lincoln Park still counts as a style the list holds (no amber warning rule)');
  want(now.soNote, 'order screen says 2 lines priced S/O (Masonite + 22 mirror)');
  want(!now.nothingWarning, 'no "price list has nothing for" warning');
  want(old.lincoln.unit === 133.26 && old.kingston.unit === 197.39, 'older database without the column: list loads the old way');
  want(now.m22 === null, '22 x 6/8 mirror is S/O');
  want(now.m24 === 432.55, '24 x 6/8 mirror keeps its price');
  want(now.m22tall === 479.09, '22 x 7/0 mirror keeps its price');
  want(mid.lincoln.unit === null && mid.m22 === 432.55 && mid.kingston.unit === 197.39,
       'database without so_widths: Masonite still S/O, mirror priced as before');
  const errs = now.errors.concat(old.errors, mid.errors);
  console.log('ERRORS:', JSON.stringify(errs));
  process.exit(fails.length || errs.length ? 1 : 0);
})();
