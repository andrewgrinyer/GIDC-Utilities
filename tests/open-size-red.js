// Measurement app 2.92: an empty opening width or height has a red outline and red prompt (Andrew, 9 Dec).
//   SHOTS=/tmp/shots node tests/open-size-red.js
//
//   node tests/dock-bottom.js
//
// Runs the app against a stand in for Supabase and the companycam edge
// function (never the real ones, never CompanyCam itself), on a phone.
// Prints PASS or FAIL per check, exits 1 on any.

const { chromium, devices } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'measurement-app');
const PHOTO = path.join(DIR, '1-lite-clear.jpg');

const today = new Date().toISOString().slice(0, 10);
const rows = [
  {id: 'j1', customer: 'Mary Smith', owner_name: 'Nick Matsias', openings: 0, updated: new Date().toISOString(), status: 'active',
   rep: 'Nick Matsias', closets: '0', address: '12 Main St', city: 'Cambridge', phone: '519 555 0101', email: '', quoteNo: ''},
  {id: 'j2', customer: 'Old Customer', owner_name: 'Nick Matsias', openings: 0, updated: new Date().toISOString(), status: 'active',
   rep: 'Nick Matsias', closets: '0', address: '4 Elm Ave', city: 'Ayr', phone: '', email: '', quoteNo: ''}];
const full = id => { const j = rows.find(x => x.id === id); return {id, customer: j.customer, owner: j.owner_name, address: j.address, city: j.city,
  phone: j.phone, email: j.email, date: id === 'j2' ? '2025-01-10' : today, salesRep: j.rep, docType: 'Estimate - Financing', leadTime: '',
  defaults: {}, sizing: 2, openings: [], closets: [], materials: [{desc:'',price:'',qty:''},{desc:'',price:'',qty:''},{desc:'',price:'',qty:''}]}; };

let origin, calls = [], down = false;
const body = q => new Promise(ok => { let b = ''; q.on('data', c => b += c); q.on('end', () => ok(b)); });
const server = http.createServer(async (q, r) => {
  const u = decodeURIComponent(q.url);
  const send = (code, obj) => { r.statusCode = code; r.setHeader('Content-Type', 'application/json'); r.end(JSON.stringify(obj)); };
  if(u.startsWith('/rest/v1/jobs?select=data&id=eq.')) return send(200, [{data: full(u.split('eq.')[1])}]);
  if(u.startsWith('/rest/v1/jobs?select=')) return send(200, rows);
  if(u === '/rest/v1/jobs' && q.method === 'POST'){ await body(q); return send(201, []); }
  if(u === '/functions/v1/companycam'){
    const b = JSON.parse(await body(q) || '{}'); calls.push(b);
    if(down) return send(502, {error: 'Could not reach CompanyCam just now', retry: true});
    if(b.action === 'project') return send(200, {ok: true, project: '555', url: 'https://app.companycam.com/projects/555', how: 'created'});
    if(b.action === 'photo') return send(200, {ok: true, project: '555', url: 'https://app.companycam.com/projects/555', photo: 'p' + calls.length, credited: true});
    if(b.action === 'users') return send(200, {ok: true, companycamUsers: 3, team: [
      {name: 'Nick Matsias', email: 'nick@grinyer.ca', role: 'sales', inCompanyCam: false},
      {name: 'Andrew Grinyer', email: 'andrew@grinyer.ca', role: 'admin', inCompanyCam: true}]});
  }
  if(u.startsWith('/rest/') || u.startsWith('/auth/') || u.startsWith('/functions/')) return send(200, []);
  let p = u.split('?')[0]; if(p === '/') p = '/index.html';
  const f = path.join(DIR, p);
  if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  let out = fs.readFileSync(f);
  if(p === '/index.html') out = out.toString('utf8').replace("supabaseUrl: 'https://baakegbtuygtldksmant.supabase.co'", "supabaseUrl: '" + origin + "'");
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : p.endsWith('.png') ? 'image/png' : p.endsWith('.jpg') ? 'image/jpeg' : 'text/html');
  r.end(out);
});

let fails = 0;
const check = (name, ok, got) => {
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 400)));
  if(!ok) fails++;
};
const dockAt = page => page.evaluate(() => { const d = document.querySelector('.dock'), r = d.getBoundingClientRect();
  return {shown: getComputedStyle(d).display !== 'none', bottom: Math.round(r.bottom), h: innerHeight, vv: Math.round(visualViewport.offsetTop + visualViewport.height)}; });

(async () => {
  await new Promise(ok => server.listen(0, ok));
  origin = 'http://127.0.0.1:' + server.address().port;
  const browser = await chromium.launch();
  const page = await (await browser.newContext(devices['iPhone 13'])).newPage();
  const errors = []; page.on('pageerror', e => errors.push(String(e)));
  await page.goto(origin + '/'); await page.waitForTimeout(300);
  await page.evaluate(async () => { session = {access_token: 'x', user: {id: 'u1', email: 'nick@grinyer.ca'}};
    state.me = {name: 'Nick Matsias', role: 'sales'}; state.jobs = await loadIndex(); state.job = null; state.view = 'jobs'; render(); });
  await page.evaluate(() => document.querySelector('[data-open="j1"] b').click()); await page.waitForSelector('.ccam-card');
  await page.click('[data-addop="1"]'); await page.waitForTimeout(400);
  const look = f => page.evaluate(f => { const b = document.querySelector('.padbox[data-padof="' + f + '"]'); if(!b) return null;
    const c = getComputedStyle(b); return {cls: b.className, text: b.textContent.trim(), border: c.borderTopColor, bw: c.borderTopWidth, bs: c.borderTopStyle, color: c.color}; }, f);
  let w = await look('openW'), h = await look('openH');
  const red = x => x && x.border === 'rgb(200, 16, 46)' && x.color === 'rgb(200, 16, 46)' && x.bw === '2px' && x.bs === 'solid';
  check('empty width: red outline and red text', red(w), w);
  check('empty width says Tap to enter the width', w && w.text === 'Tap to enter the width', w);
  check('empty height: red outline and red text', red(h), h);
  check('empty height says Tap to enter the height', h && h.text === 'Tap to enter the height', h);
  if(process.env.SHOTS){ await page.locator('.open-sz').first().scrollIntoViewIfNeeded(); await page.screenshot({path: path.join(process.env.SHOTS, 'open-size-empty.png')}); }
  await page.evaluate(() => { const op = state.job.openings[0]; op.openW = '30'; render(); }); await page.waitForTimeout(200);
  w = await look('openW'); h = await look('openH');
  check('width entered: back to normal', w && !/\bneed\b/.test(w.cls) && /\bset\b/.test(w.cls) && !red(w) && w.text === '30"', w);
  check('height still empty: still red', red(h), h);
  if(process.env.SHOTS){ await page.locator('.open-sz').first().scrollIntoViewIfNeeded(); await page.screenshot({path: path.join(process.env.SHOTS, 'open-size-half.png')}); }
  await page.evaluate(() => { const op = state.job.openings[0]; op.openH = '80'; render(); }); await page.waitForTimeout(200);
  h = await look('openH');
  check('height entered: back to normal', h && !/\bneed\b/.test(h.cls) && !red(h), h);
  check('no script errors', errors.length === 0, errors);
  await browser.close(); server.close();
  console.log(fails ? fails + ' FAILED' : 'ALL PASS'); process.exit(fails ? 1 : 0);
})();
