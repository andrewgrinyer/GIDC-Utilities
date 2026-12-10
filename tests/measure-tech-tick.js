// Tools 3.16, Andrew 10 Dec 2026: Measure Tech is a tick on the People
// screen, on top of any team access (some people sell AND measure), not a
// team access of its own. Fake Supabase, nothing leaves the machine.
//   node tests/measure-tech-tick.js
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
let ME = {id:'a1', name:'Andrew', role:'admin', dealer_role:null, active:true, email_verified_at:'x'};
let withTick = true;
const rows = () => [
  {id:'a1', name:'Andrew', email:'a@g.ca', role:'admin', dealer_role:null, dealer_id:null, active:true, measure_tech:false},
  {id:'s2', name:'Nick Sales', email:'n@g.ca', role:'sales', dealer_role:null, dealer_id:null, active:true, measure_tech:false},
  {id:'t3', name:'Kevin Tech', email:'k@g.ca', role:null, dealer_role:null, dealer_id:null, active:true, measure_tech:true},
].map(r => { if(!withTick) delete r.measure_tech; return r; });
let fails = 0; const check = (name, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok ? '' : ' ' + JSON.stringify(got))); if(!ok) fails++; };
(async () => {
  await serve(ROOT + '/tools-site', 8731);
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
    if(u.pathname === '/functions/v1/create-dealer-user') return j({ok:true});
    return j([]);
  });
  await page.goto('http://localhost:8731/');
  await page.evaluate(() => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id:'a1', email:'a@g.ca'}})));
  await page.goto('http://localhost:8731/');
  const tiles = async () => page.$$eval('#grid .tile b', t => t.map(x => x.textContent));
  check('Final Measure tile for an administrator, linking to finalmeasure.gidc.ca',
    (await tiles()).includes('Final Measure') && await page.getAttribute('a.tile[href*="finalmeasure"]', 'href') === 'https://finalmeasure.gidc.ca/');
  await page.click('#si-people'); await page.waitForSelector('#people table');
  const heads = await page.$$eval('#people thead th', t => t.map(x => x.textContent));
  check('People has a Measure Tech column beside Team access', heads[1] === 'Team access' && heads[2] === 'Measure Tech', heads);
  const teamOpts = await page.$$eval('select[data-team="s2"] option', o => o.map(x => x.textContent));
  check('Measure Tech is no longer a team access choice', !teamOpts.includes('Measure Tech') && teamOpts.includes('Sales'), teamOpts);
  check('Kevin shows ticked, Nick not', await page.isChecked('input[data-mtech="t3"]') && !(await page.isChecked('input[data-mtech="s2"]')));
  await page.screenshot({path:'/tmp/measure-tech-people.png', fullPage:true});
  await page.check('input[data-mtech="s2"]'); await page.waitForTimeout(300);
  const w = writes.filter(x => x.m === 'PATCH').pop();
  check('ticking Nick (Sales) saves only measure_tech, his Sales stays', w && /id=eq.s2/.test(w.path) && JSON.stringify(w.body) === '{"measure_tech":true}', w);
  await page.fill('#nu-name', 'Tess Tech'); await page.fill('#nu-email', 'tess@g.ca');
  await page.selectOption('#nu-team', ''); await page.check('#nu-tech');
  await page.click('[data-add]'); await page.waitForTimeout(300);
  const c = writes.filter(x => x.path.includes('create-dealer-user')).pop();
  check('a new login can be Measure Tech with no team access', c && c.body.measure_tech === true && !c.body.role, c && c.body);
  withTick = false; await page.evaluate(() => loadPeople()); await page.waitForTimeout(300);
  const note = await page.textContent('#people');
  check('before the SQL runs it says what to do instead of a dead column', /appears once final-measure.sql has run/.test(note));
  const admin = ME;
  ME = {id:'a1', name:'Nick', role:'sales', active:true, email_verified_at:'x', measure_tech:false};
  await page.goto('http://localhost:8731/'); await page.waitForSelector('#grid .tile');
  check('no tile for Sales without the tick', !(await tiles()).includes('Final Measure'), await tiles());
  ME = Object.assign({}, ME, {measure_tech:true});
  await page.goto('http://localhost:8731/'); await page.waitForSelector('#grid .tile');
  check('tile for Sales with the tick, and his sales tools stay', (await tiles()).includes('Final Measure') && (await tiles()).includes('GIDC Quotation Utility'), await tiles());
  ME = admin;
  await page.goto('http://localhost:8731/'); await page.waitForSelector('#grid .tile');
  const groups = await page.$$eval('#grid h2.grp', h => h.map(x => x.textContent));
  check('sections are Sales, Project Management, Production, Installation, Accounting',
    JSON.stringify(groups) === JSON.stringify(['Sales','Project Management','Production','Installation','Accounting']), groups);
  const where = await page.evaluate(() => { const out = {}; let g = '(top)';
    document.querySelectorAll('#grid > *').forEach(e => { if(e.matches('h2.grp')) g = e.textContent; else out[e.querySelector('b').textContent] = g; }); return out; });
  console.log(JSON.stringify(where));
  check('Project Management holds Final Measure and the dealer portal; Quotation Utility under Sales',
    where['Final Measure'] === 'Project Management' && where['GIDC Dealer Portal'] === 'Project Management' && where['GIDC Quotation Utility'] === 'Sales', where);
  await page.screenshot({path:'/tmp/tools-sections.png', fullPage:true});
  check('no page errors', !errs.length, errs);
  await b.close(); process.exit(fails ? 1 : 0);
})();
