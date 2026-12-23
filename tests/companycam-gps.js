// Measurement app 2.96/2.97: CompanyCam photos carry the phone's GPS position (Andrew, 9 Dec).
//   node tests/companycam-gps.js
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
  const run = async (allow, offline) => {
    const ctx = await browser.newContext(Object.assign({}, devices['iPhone 13'], allow ? {geolocation:{latitude:43.3601, longitude:-80.3123}, permissions:['geolocation']} : {}));
    const page = await ctx.newPage();
    const errors = []; page.on('pageerror', e => errors.push(String(e)));
    await page.goto(origin + '/'); await page.waitForTimeout(300);
    await page.evaluate(async () => { session = {access_token: 'x', user: {id: 'u1', email: 'nick@grinyer.ca'}};
      state.me = {name: 'Nick Matsias', role: 'sales'}; state.jobs = await loadIndex(); state.job = null; state.view = 'jobs'; render(); });
    await page.evaluate(() => document.querySelector('[data-open="j1"] b').click()); await page.waitForSelector('.ccam-card');
    await page.click('[data-addop="1"]'); await page.waitForTimeout(400);
    calls = []; if(offline) down = true;
    const [fc] = await Promise.all([page.waitForEvent('filechooser'), page.click('[data-ccam="door"][data-ccone]')]);
    await fc.setFiles(PHOTO); await page.waitForTimeout(1500);
    const said = await page.evaluate(() => document.getElementById('toast').textContent);
    const queued = await page.evaluate(async () => (await ccamAll()).map(x => ({lat:x.lat, lon:x.lon})));
    if(offline){ down = false; await page.evaluate(() => ccamSend()); await page.waitForTimeout(1500); }
    const sent = calls.filter(c => c.action === 'photo').map(c => ({lat:c.lat, lon:c.lon, label:c.label}));
    const watching = await page.evaluate(() => ccamGps.watch != null);
    await ctx.close();
    return {queued, sent, errors, watching, said};
  };
  let r = await run(true, false);
  check('the photo goes with the GPS position', r.sent.length === 1 && Math.abs(r.sent[0].lat - 43.3601) < 1e-6 && Math.abs(r.sent[0].lon + 80.3123) < 1e-6, r);
  check('GPS is watched while photos are being taken', r.watching, r);
  check('the rep is told the photo has its GPS position', /with GPS position/.test(r.said), r.said);
  check('no script errors (allowed)', r.errors.length === 0, r.errors);
  r = await run(true, true);
  check('with no signal the position waits with the photo', r.queued.length === 1 && Math.abs(r.queued[0].lat - 43.3601) < 1e-6, r);
  check('and goes with it when signal is back', r.sent.length >= 1 && Math.abs(r.sent[r.sent.length - 1].lat - 43.3601) < 1e-6, r);
  r = await run(false, false);
  check('location not allowed: the photo still goes, with no position', r.sent.length === 1 && r.sent[0].lat == null && r.sent[0].label === 'Opening 1', r);
  check('and is told there is no GPS position', /no GPS position/.test(r.said), r.said);
  check('no script errors (not allowed)', r.errors.length === 0, r.errors);
  await browser.close(); server.close();
  console.log(fails ? fails + ' FAILED' : 'ALL PASS'); process.exit(fails ? 1 : 0);
})();
