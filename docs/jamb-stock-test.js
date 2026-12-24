// Order Supplies, Shop: jamb stock coming off on Phase 1 jamb installs (Tools 3.142).
// Fake Supabase, clock held at Thursday 24 December 2026. Nothing leaves the machine.
//   node docs/jamb-stock-test.js   (SHOTS=/some/dir to save pictures)
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const ROOT = path.join(__dirname, '..'), SHOTS = process.env.SHOTS || '';
function serve(dir, port){ return new Promise(ok => http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p.endsWith('/')) p += 'index.html';
  const f = path.join(dir, p);
  if(!fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', f.endsWith('.js') ? 'text/javascript' : 'text/html'); r.end(fs.readFileSync(f));
}).listen(port, ok)); }
const ELM = {id:'s1', name:'Elmira Doors & Trim', email:'mike@elmiradoorandtrim.com', note:null};
const J = (id, name, spec, warn, sort, sup) => ({id, category:'shop', shop_name:name, supplier_item:name, supplier_id:sup === undefined ? 's1' : sup,
  unit:'piece', uses:'jamb', spec, per_unit:'1', waste_pct:'0.0', warn_qty:String(warn), standard_order:String(warn), order_step:'1.00', pack_name:'Piece', sort});
const ITEMS = [J('j1', "4 5/8 Jamb 7' FJP Primed", 'width=4 5/8; length=7 ft', 20, 60), J('j2', "4 5/8\" Jamb 8' FJP Primed", 'width=4 5/8; length=8 ft', 10, 61),
               J('j3', "6 5/8\" Jamb 7' FJP Primed", 'width=6 5/8; length=7 ft', 10, 62), J('j4', "6 5/8\" Jamb 8' FJP Primed", 'width=6 5/8; length=8 ft', 10, 63, null)];
ITEMS.push({id:'sh', category:'install', shop_name:'Shims', supplier_item:null, supplier_id:null, unit:'bundle', uses:'jamb', spec:'shims',
  per_unit:'6', waste_pct:'0.0', warn_qty:null, standard_order:null, order_step:null, pack_name:null, sort:10});
let CAT = 'shop';
const COUNTS = ['j1', 'j2', 'j3', 'j4'].map((id, i) => ({id:'c' + i, item_id:id, qty:['40', '12', '14', '6'][i], counted_on:'2026-12-21', created_at:'2026-12-21T22:00:00Z', created_by:'Nick'}));
const U = (appt, o, job, item, spec, qty, day, ahead) => ({appt_id:appt, item_id:item, spec, qty, day, access_order_id:o, order_no:String(o), job, ahead});
const JAMBS = [U(901, 5301, 'Ann Lee', 'j1', 'width=4 5/8; length=7 ft', 9, '2026-12-23', false),
               U(902, 5302, 'Bob Roy', 'j3', 'width=6 5/8; length=7 ft', 1, '2026-12-24', false),
               U(902, 5302, 'Bob Roy', 'j4', 'width=6 5/8; length=8 ft', 2, '2026-12-24', false),
               U(903, 5310, 'Cara Diaz', 'j1', 'width=4 5/8; length=7 ft', 15, '2026-12-29', true),
               U(904, 5311, 'Dev Shah', 'j2', 'width=4 5/8; length=8 ft', 6, '2026-12-30', true),
               U(904, 5311, 'Dev Shah', 'j1', 'width=4 5/8; length=7 ft', 2, '2026-12-30', true),
               U(901, 5301, 'Ann Lee', 'sh', 'shims', 3, '2026-12-23', false), U(902, 5302, 'Bob Roy', 'sh', 'shims', 1, '2026-12-24', false),
               U(903, 5310, 'Cara Diaz', 'sh', 'shims', 5, '2026-12-29', true), U(904, 5311, 'Dev Shah', 'sh', 'shims', 3, '2026-12-30', true)];
COUNTS.push({id:'c9', item_id:'sh', qty:'6', counted_on:'2026-12-21', created_at:'2026-12-21T22:00:00Z', created_by:'Nick'});
async function mock(page){
  await page.route('https://baakegbtuygtldksmant.supabase.co/**', route => {
    const u = new URL(route.request().url()), p = u.pathname;
    const j = b => route.fulfill({status:200, contentType:'application/json', body:JSON.stringify(b)});
    if(p === '/auth/v1/token') return j({access_token:'x2', refresh_token:'y2', user:{id:'a1', email:'a@g.ca'}});
    if(p === '/rest/v1/profiles') return j([{id:'a1', name:'Nick', role:'admin', active:true, email_verified_at:'2026-10-24'}]);
    if(p === '/auth/v1/user') return j({id:'a1'});
    if(p === '/rest/v1/supply_categories') return j([CAT === 'shop' ? {code:'shop', name:'Shop Supplies', po_prefix:'SHP', copy_to:'ashley@grinyer.ca', sort:10}
                                                     : {code:'install', name:'Install Supplies', po_prefix:'INST', copy_to:'ashley@grinyer.ca', sort:30}]);
    if(p === '/rest/v1/supply_suppliers') return j([ELM]);
    if(p === '/rest/v1/supply_items') return j(ITEMS.filter(i => i.category === CAT));
    if(p === '/rest/v1/supply_counts') return j(COUNTS.filter(c => ITEMS.some(i => i.id === c.item_id && i.category === CAT)));
    if(p === '/rest/v1/rpc/supply_jamb_use') return j(JAMBS.filter(r => ITEMS.some(i => i.id === r.item_id && i.category === CAT)));
    if(p === '/rest/v1/rpc/supply_taken') return j([]);
    return j([]);
  });
}
const failed = [], check = (ok, what) => { console.log((ok ? 'ok   ' : 'FAIL ') + what); if(!ok) failed.push(what); };
const card = (page, name) => page.$$eval('.sc', (cs, nm) => (cs.find(c => c.querySelector('.nm').innerText.trim().startsWith(nm)) || {innerText:''}).innerText.replace(/\s+/g, ' '), name);
(async () => {
  await serve(ROOT + '/tools-site', 8731);
  const b = await chromium.launch(), errs = [];
  const page = await b.newPage({viewport:{width:1280, height:900}, deviceScaleFactor: SHOTS ? 2 : 1});
  page.on('pageerror', e => errs.push(e.message));
  await page.clock.setFixedTime(new Date('2026-12-24T11:00:00'));
  await mock(page);
  await page.goto('http://localhost:8731/');
  await page.evaluate(() => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id:'a1', email:'a@g.ca'}})));
  await page.goto('http://localhost:8731/supplies/order/?c=shop');
  await page.waitForSelector('.sc');
  const a = await card(page, "4 5/8 Jamb 7'");
  console.log(a);
  check(/^.*\b31 pieces in stock/.test(a), '4 5/8 7 ft: 40 counted less 9 installed = 31');
  check(/9 installed/.test(a), 'says how it came off');
  check(/Next 2 weeks 17 \(2 jobs\)/.test(a), 'next two weeks 17 pieces from 2 booked jobs');
  const d = await card(page, '6 5/8" Jamb 8\'');
  check(/4 pieces in stock/.test(d), '6 5/8 8 ft: 6 less 2 taken today = 4');
  console.log('ERRORS:', errs);
  if(SHOTS){ await page.screenshot({path: path.join(SHOTS, '1-jamb-stock-cards.png'), fullPage: false}); }
  CAT = 'install';
  await page.goto('http://localhost:8731/supplies/order/?c=install');
  await page.waitForSelector('.sc');
  const sh = await card(page, 'Shims');
  console.log(sh);
  check(/5\.3 bundles in stock/.test(sh), 'shims: 6 bundles less 4 openings / 6 = 5.3');
  check(/Next 2 weeks 1\.3 \(2 jobs\)/.test(sh), 'shims next two weeks: 8 openings = 1.3 bundles');
  if(SHOTS){ await page.screenshot({path: path.join(SHOTS, '2-shims-install-supplies.png'), fullPage: false}); }
  console.log('FAILED:', failed);
  await b.close();
  process.exit(failed.length || errs.length ? 1 : 0);
})();
