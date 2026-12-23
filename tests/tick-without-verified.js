// Andrew 21 Dec 2026: the live profiles table has no email_verified_at. A sales
// login with the Measure Tech tick must still see Final Measure and the dealer
// portal tile, and get in to the portal; without the tick nothing changes.
// The fake database refuses unknown columns with a 400, as the real one does.
//   node tests/tick-without-verified.js
const { chromium } = require('playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const ROOT = path.join(__dirname, '..');
const serve = (dir, port) => http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p.endsWith('/')) p += 'index.html';
  const f = path.join(ROOT, dir, p); if(!fs.existsSync(f)){ r.statusCode = 404; return r.end(); }
  r.setHeader('Content-Type', f.endsWith('.js') ? 'text/javascript' : 'text/html'); r.end(fs.readFileSync(f));
}).listen(port);
const LIVE = ['active','change_order','created_at','dealer_id','dealer_role','email','id','measure_tech','name','role'];
let fails = 0; const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : ' ' + JSON.stringify(got))); if(!ok) fails++; };
(async () => {
  const s1 = serve('tools-site', 8751), s2 = serve('dealer-portal', 8752), b = await chromium.launch();
  const run = async (me, port) => {
    const page = await (await b.newContext()).newPage();
    await page.route('https://baakegbtuygtldksmant.supabase.co/**', r => {
      const u = new URL(r.request().url()), j = (x, s = 200) => r.fulfill({status:s, contentType:'application/json', body:JSON.stringify(x)});
      if(u.pathname === '/rest/v1/profiles'){
        const cols = (u.searchParams.get('select') || '').split(',');
        if(cols.some(c => !LIVE.includes(c))) return j({code:'42703'}, 400);
        return j([Object.fromEntries(cols.map(c => [c, me[c] === undefined ? null : me[c]]))]);
      }
      if(u.pathname === '/rest/v1/dealers') return j([{id:'G1', name:'Grinyer', slug:'GRINYER', active:true}]);
      return j([]);
    });
    await page.addInitScript(() => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id:'n1', email:'n@g.ca'}})));
    await page.goto('http://localhost:' + port + '/'); await page.waitForTimeout(1500);
    return page;
  };
  const N = {id:'n1', name:'Sales Person', role:'sales', active:true, measure_tech:true};
  const tiles = async me => (await run(me, 8751)).$$eval('#grid .tile b', t => t.map(x => x.textContent));
  let t = await tiles(N);
  check('sales with the tick sees Final Measure', t.includes('Final Measure'), t);
  check('and the dealer portal', t.includes('GIDC Dealer Portal'), t);
  check('and no admin tile', !t.includes('QuickBooks Connection') && !t.includes('Sales Map'), t);
  t = await tiles({...N, measure_tech:false});
  check('sales without the tick does not see Final Measure', !t.includes('Final Measure') && t.includes('GIDC Quotation Utility'), t);
  t = await tiles({...N, active:false});
  check('a stood down login sees nothing', !t.length, t);
  const who = p => p.evaluate(() => ({house: !!state.me && isHouse(), admin: isAdmin(), order: canOrder(), text: document.body.innerText.slice(0, 200)}));
  let w = await who(await run(N, 8752));
  check('portal opens on Grinyer\'s side, not as admin, no ordering', w.house && !w.admin && !w.order, w);
  w = await who(await run({...N, measure_tech:false}, 8752));
  check('portal without the tick is still refused', !w.house, w);
  await b.close(); s1.close(); s2.close(); process.exit(fails ? 1 : 0);
})();
