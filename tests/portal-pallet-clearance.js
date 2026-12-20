// Dealer portal 2.36 (Andrew 20 Dec 2026): Clear for Packing on a pallet,
// against a fake Supabase. Nothing leaves the machine.
//   node tests/portal-pallet-clearance.js [shots folder]
// Shows Waiting for Clearance on a new pallet, clears it through the
// pallet_clear RPC (with the confirm), shows Cleared for Packing, Packing once
// the shop has a door on, Take Clearance Off, and Packed. Also: an empty
// pallet gets no button, and a database without the new columns shows nothing.
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const ROOT = path.join(__dirname, '..');
const SHOTS = process.argv[2] || null;
http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p.endsWith('/')) p += 'index.html';
  const f = path.join(ROOT, 'dealer-portal', p);
  if(!fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', 'text/html'); r.end(fs.readFileSync(f));
}).listen(8718);

const order = (id, ref) => ({id, dealer_id:'D1', order_ref:ref, customer_name:'SFD', status:'in_production',
  door_count:3, panel_count:3, created_at:'2026-12-18', files:[], pallet_name:'SFD 1220-1',
  form:{rows:[{id:'a', qty:3, doorType:'Single Swing', doorStyle:'Kingston', width:30, height:80}]}});
const ORDERS = [order('o1', 'SFD - Benech'), order('o2', 'SFD - Mason')];
const PALLETS = [{id:'P1', name:'SFD 1220-1', dealer_id:'D1', dealer:'South Florida', built_on:'2026-12-20', doors:6, max_rows:40},
                 {id:'P2', name:'SFD 1220-2', dealer_id:'D1', dealer:'South Florida', built_on:'2026-12-20', doors:0, max_rows:40}];
const DB = {P1:{id:'P1', cleared_at:null, cleared_by:null, packed_at:null, packed_by:null},
            P2:{id:'P2', cleared_at:null, cleared_by:null, packed_at:null, packed_by:null}};
let MARKS = [], CALLS = [], NOCOLS = false;
const ME = {id:'a1', name:'Andrew', role:'admin', active:true, email_verified_at:'2026-10-01'};

(async () => {
  const fails = [];
  const ok = (c, m) => { console.log((c ? 'ok   ' : 'FAIL ') + m); if(!c) fails.push(m); };
  const b = await chromium.launch();
  const page = await b.newPage({viewport:{width:1300, height:900}, deviceScaleFactor: SHOTS ? 2 : 1});
  page.on('pageerror', e => fails.push('page error: ' + e.message));
  await page.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const q = route.request(), u = new URL(q.url()), m = q.method();
    const j = (x, st) => route.fulfill({status:st || 200, contentType:'application/json', body:JSON.stringify(x)});
    switch(u.pathname){
      case '/auth/v1/user': return j({id:ME.id});
      case '/rest/v1/profiles': return j([ME]);
      case '/rest/v1/dealers': return j([{id:'D1', name:'South Florida', slug:'SOUTHFLORIDA', active:true}]);
      case '/rest/v1/dealer_orders': return j(ORDERS);
      case '/rest/v1/pallet_totals': return j(PALLETS);
      case '/rest/v1/pallet_orders': return j([{order_id:'o1', pallet_id:'P1', position:1}, {order_id:'o2', pallet_id:'P1', position:2}]);
      case '/rest/v1/pallets':
        if(NOCOLS) return j({message:'column pallets.cleared_at does not exist'}, 400);
        return j(Object.values(DB));
      case '/rest/v1/pack_marks': return j(MARKS);
      /* enough of a price list for Invoice pallet to open */
      case '/rest/v1/wholesale_prices': return j([{style:'Kingston', size_key:"6'8|Hollow", price:150}]);
      case '/rest/v1/wholesale_extras': return j([{key:'reRail', amount:20}]);
      case '/rest/v1/rpc/pallet_clear': {
        const a = JSON.parse(q.postData()); CALLS.push(a);
        DB[a.p_pallet].cleared_at = a.p_clear ? '2026-12-20T14:05:00Z' : null;
        DB[a.p_pallet].cleared_by = a.p_clear ? 'Andrew' : null;
        return j({ok:true, cleared:a.p_clear});
      }
    }
    return j([]);
  });
  await page.goto('http://localhost:8718/');
  await page.evaluate(id => localStorage.setItem('gidc:session', JSON.stringify(
    {access_token:'x', refresh_token:'y', user:{id, email:'a@gidc.ca'}})), ME.id);
  await page.goto('http://localhost:8718/'); await page.waitForSelector('tr[data-open]');
  ok(/2\.37/.test(await page.evaluate(() => BUILD)), 'build 2.37');
  await page.click('button[data-pallets]');
  await page.click('[data-palopen="P1"]');
  const head = () => page.textContent('.pal-card:has([data-palopen="P1"]) .pal-h .nm');
  const card = () => page.textContent('.pal-card:has([data-palopen="P1"])');
  ok(/Waiting for Clearance/.test(await head()), 'new pallet: Waiting for Clearance chip: ' + await head());
  ok(/cannot scan any door onto it until you press Clear for Packing/.test(await card()), 'note says the shop cannot scan yet');
  ok(!(await page.$('[data-palclear="P2"]')), 'an empty pallet has no Clear for Packing button');
  if(SHOTS) await page.screenshot({path:path.join(SHOTS, 'portal-1-waiting.png')});
  await page.click('[data-palclear="P1"]');
  await page.waitForSelector('[data-sure="yes"]');
  ok(/SFD - Benech, SFD - Mason/.test(await page.textContent('#sure')), 'confirm lists the orders on it');
  if(SHOTS) await page.screenshot({path:path.join(SHOTS, 'portal-2-confirm.png')});
  await page.click('[data-sure="yes"]');
  await page.waitForTimeout(500);
  ok(CALLS.length === 1 && CALLS[0].p_clear === true && CALLS[0].p_pallet === 'P1', 'pallet_clear called with clear true');
  ok(/Cleared for Packing/.test(await head()) && /Cleared for Packing.*by Andrew/.test(await card()), 'now Cleared for Packing, by Andrew');
  ok(!!(await page.$('[data-palclear="P1"][data-palclearto="off"]')), 'Take Clearance Off button shows');
  if(SHOTS) await page.screenshot({path:path.join(SHOTS, 'portal-3-cleared.png')});
  MARKS = [{pallet_id:'P1'}, {pallet_id:'P1'}];
  await page.click('[data-palshipped], [data-back]').catch(() => {});
  await page.click('button[data-pallets]').catch(() => {});
  await page.evaluate(async () => { await refreshPallets(); render(); });
  ok(/Packing/.test(await head()) && /has 2 on so far/.test(await card()), 'shop has 2 on: Packing');
  await page.click('[data-palclear="P1"][data-palclearto="off"]');
  await page.waitForTimeout(500);
  ok(CALLS.length === 2 && CALLS[1].p_clear === false, 'Take Clearance Off calls clear false, no confirm');
  ok(/Waiting for Clearance/.test(await head()) && /2 doors were already on/.test(await card()), 'back to Waiting for Clearance, ticks mentioned');
  DB.P1.packed_at = '2026-12-20T15:00:00Z'; DB.P1.packed_by = 'Kevin'; DB.P1.cleared_at = '2026-12-20T14:05:00Z';
  await page.evaluate(async () => { await refreshPallets(); render(); });
  ok(/Packed/.test(await head()) && /Packed.*by Kevin/.test(await card()) && !(await page.$('[data-palclear="P1"]')), 'packed: Packed chip, no clearance button');
  // 2.37: the weight the shop typed shows, and starts Shipment lbs on Invoice pallet
  DB.P1.weight_lbs = 412.5; DB.P1.weight_by = 'Kevin'; DB.P1.weight_at = '2026-12-20T15:02:00Z';
  await page.evaluate(async () => { await refreshPallets(); render(); });
  ok(/Weight 412.5 lbs.*Kevin/.test(await card()), 'packed note shows the weight and who');
  await page.click('button[data-invopen="P1"]');
  await page.waitForFunction(() => state.inv && state.inv.customs, null, {timeout: 8000}).catch(() => {});
  const cus = await page.evaluate(() => state.inv && state.inv.customs && [state.inv.customs.grossWt, state.inv.customs.palletCt, state.inv.customs.make]);
  console.log('     customs on Invoice pallet: ' + JSON.stringify(cus));
  ok(cus && cus[0] === '412.5' && cus[1] === '1', 'Invoice pallet starts Shipment lbs at 412.5, 1 pallet');
  if(SHOTS) await page.screenshot({path:path.join(SHOTS, 'portal-4-invoice-weight.png')});
  await page.click('button[data-pallets]').catch(() => {});
  await page.evaluate(() => { state.inv = null; state.view = 'pallets'; render(); });
  NOCOLS = true;
  await page.evaluate(async () => { await refreshPallets(); render(); });
  ok(!/Waiting for Clearance|Cleared for Packing/.test(await card()) && !(await page.$('[data-palclear]')), 'a database without packing.sql 3.39 shows no clearance at all');
  await b.close();
  console.log(fails.length ? '\n' + fails.length + ' FAILED' : '\nall passed');
  process.exit(fails.length ? 1 : 0);
})();
