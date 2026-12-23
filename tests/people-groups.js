// Tools 3.82, Andrew 22 Dec 2026: the People screen groups logins into
// Employees, Dealers and Suppliers, each group opens and closes, and a
// search box finds anybody. Suppliers carry profiles.supplier_name and no
// access. Fake Supabase, nothing leaves the machine.
//   node tests/people-groups.js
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
const ME = {id:'a1', name:'Andrew Grinyer', role:'admin', dealer_role:null, active:true, email_verified_at:'x'};
const base = {active:true, measure_tech:false, change_order:false, supplier_name:null, dealer_id:null, dealer_role:null, dealer_name:null, role:null};
const rows = () => [
  {id:'a1', name:'Andrew Grinyer', email:'a@g.ca', role:'admin'},
  {id:'s2', name:'Nick Sales', email:'n@g.ca', role:'sales', dealer_role:'dealer', dealer_id:'G', dealer_name:'Grinyer'},
  {id:'m3', name:'Mike Shop', email:'mike@shop.gidc.ca', role:'manufacturing'},
  {id:'t4', name:'Tess Tech', email:'t@g.ca', measure_tech:true},
  {id:'d5', name:'Biagio Savarino', email:'sav@aol.com', dealer_role:'dealer_admin', dealer_id:'D2', dealer_name:'Savs Services'},
  {id:'d6', name:'Aaron Benech', email:'ab@sfd.com', dealer_role:'dealer', dealer_id:'D1', dealer_name:'South Florida'},
  {id:'d7', name:'Zed Benech', email:'zb@sfd.com', dealer_role:'dealer', dealer_id:'D1', dealer_name:'South Florida'},
  {id:'p8', name:'Elmira Supplier', email:'elmira@masonite.com', supplier_name:'Masonite'},
].map(r => Object.assign({}, base, r));
let fails = 0; const check = (name, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok ? '' : ' ' + JSON.stringify(got))); if(!ok) fails++; };
(async () => {
  await serve(ROOT + '/tools-site', 8733);
  fs.mkdirSync('/tmp/shots', {recursive:true});
  const b = await chromium.launch(); const page = await b.newPage({deviceScaleFactor:1, viewport:{width:1400, height:1000}});
  const errs = []; page.on('pageerror', e => errs.push(e.message)); page.on('dialog', d => d.accept());
  await page.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const req = route.request(), u = new URL(req.url()), m = req.method();
    const j = (x, s=200) => route.fulfill({status:s, contentType:'application/json', body:JSON.stringify(x)});
    if(m !== 'GET') writes.push({m, path:u.pathname + u.search, body:req.postData() ? JSON.parse(req.postData()) : null});
    if(u.pathname === '/rest/v1/profiles' && m === 'GET') return j([ME]);
    if(u.pathname === '/rest/v1/portal_users') return j(rows());
    if(u.pathname === '/rest/v1/dealers') return j([{id:'D1', name:'South Florida', active:true}, {id:'D2', name:'Savs Services', active:true}, {id:'G', name:'Grinyer', active:true}]);
    if(u.pathname === '/rest/v1/app_settings') return j([{value:'false'}]);
    if(u.pathname === '/rest/v1/profiles' && m === 'PATCH') return j([{id:'x'}]);
    if(u.pathname === '/functions/v1/create-dealer-user') return j({ok:true});
    return j([]);
  });
  await page.goto('http://localhost:8733/');
  await page.evaluate(() => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id:'a1', email:'a@g.ca'}})));
  await page.goto('http://localhost:8733/');
  await page.click('#si-people'); await page.waitForSelector('#people table');
  const vis = () => page.$$eval('#people tr.person:not([hidden]) td.who b', t => t.map(x => x.textContent));
  const heads = await page.$$eval('#people tr.grp:not([hidden]) button', t => t.map(x => x.textContent.replace(/\s+/g, ' ').trim()));
  check('three groups with counts', heads.length === 3 && /^.Employees 4 logins$/.test(heads[0]) && /Dealers 3 logins$/.test(heads[1]) && /Suppliers 1 login$/.test(heads[2]), heads);
  const order = await page.$$eval('#people tbody tr', t => t.map(x => x.classList.contains('grp') ? '#' + x.dataset.grp
    : x.classList.contains('co') ? '@' + x.textContent : (x.querySelector('td.who b') || {}).textContent));
  check('employees (staff with dealer access stay employees), dealers by company, suppliers by company', JSON.stringify(order) === JSON.stringify(
    [undefined, '#emp', 'Andrew Grinyer', 'Mike Shop', 'Nick Sales', 'Tess Tech', '#dlr', '@Savs Services', 'Biagio Savarino',
     '@South Florida', 'Aaron Benech', 'Zed Benech', '#sup', '@Masonite', 'Elmira Supplier']), order);
  await page.screenshot({path:'/tmp/shots/people-groups.png', fullPage:true});
  await page.click('[data-grptoggle="dlr"]');
  check('closing Dealers hides its people and companies', !(await vis()).includes('Aaron Benech') &&
    await page.$eval('#people tr.co[data-co="South Florida"]', x => x.hidden), await vis());
  check('closed is remembered', JSON.parse(await page.evaluate(() => localStorage.getItem('gidc-people-closed'))).dlr === 1);
  await page.evaluate(() => loadPeople()); await page.waitForTimeout(300);
  check('still closed after the list reloads', !(await vis()).includes('Aaron Benech'));
  await page.fill('#ppl-q', 'benech');
  check('search finds through a closed group', JSON.stringify(await vis()) === '["Aaron Benech","Zed Benech"]', await vis());
  check('groups with nobody found are hidden while searching', await page.$eval('#people tr.grp[data-grp="emp"]', x => x.hidden));
  check('found count shown', /2 of 3 found/.test(await page.textContent('#people tr.grp[data-grp="dlr"] .count')));
  await page.screenshot({path:'/tmp/shots/people-search.png', fullPage:true});
  await page.fill('#ppl-q', 'masonite'); check('search by supplier company', JSON.stringify(await vis()) === '["Elmira Supplier"]', await vis());
  await page.fill('#ppl-q', 'mike'); check('search by sign in name', JSON.stringify(await vis()) === '["Mike Shop"]', await vis());
  await page.fill('#ppl-q', 'south flor'); check('search by dealer, two words', (await vis()).length === 2, await vis());
  await page.fill('#ppl-q', 'zzzz'); check('nobody matches message', !(await page.$eval('#ppl-none', x => x.hidden)));
  await page.fill('#ppl-q', '');
  check('clearing the search puts Dealers back closed', !(await vis()).includes('Aaron Benech') && (await vis()).includes('Elmira Supplier'));
  await page.click('[data-grptoggle="dlr"]'); check('opens again', (await vis()).includes('Aaron Benech'));
  // search keeps focus while typing
  await page.click('#ppl-q'); await page.keyboard.type('ni');
  check('typing in search keeps focus', await page.evaluate(() => document.activeElement.id) === 'ppl-q');
  await page.fill('#ppl-q', '');
  // edit a person into a supplier
  await page.click('[data-uedit="t4"]');
  await page.fill('#eu-supplier', 'Lynden Door');
  await page.click('[data-usave="t4"]'); await page.waitForTimeout(400);
  const w = writes.filter(x => x.m === 'PATCH').pop();
  check('Edit saves the supplier company on the profile', w && /id=eq.t4/.test(w.path) && JSON.stringify(w.body) === '{"supplier_name":"Lynden Door"}', w);
  // add a supplier
  await page.fill('#nu-name', 'Jo Supply'); await page.fill('#nu-email', 'jo@lynden.com'); await page.fill('#nu-supplier', 'Lynden Door');
  await page.click('[data-add="1"]'); await page.waitForTimeout(200);
  check('a supplier with team access is refused', /no team or dealer access/.test(await page.textContent('#nu-msg')));
  await page.selectOption('#nu-team', ''); await page.click('[data-add="1"]'); await page.waitForTimeout(400);
  const c = writes.filter(x => /create-dealer-user/.test(x.path)).pop();
  check('invite sent with the supplier company and no access', c && c.body.supplier_name === 'Lynden Door' && !c.body.role && !c.body.dealer_role, c);
  // narrow screen cards
  await page.setViewportSize({width:420, height:900}); await page.evaluate(() => drawPeople()); await page.waitForTimeout(200);
  await page.screenshot({path:'/tmp/shots/people-groups-phone.png', fullPage:true});
  check('build label Tools 3.82', /Tools 3\.82/.test(await page.textContent('.gidc-build')));
  check('no page errors', !errs.length, errs);
  await b.close(); process.exit(fails ? 1 : 0);
})();
