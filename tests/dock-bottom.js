// Measurement app 2.89/2.90: the bottom bar is always shown and stays at the bottom (Andrew, 8 Dec,
// iPhone: it floated up over the door form).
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
  for(const dev of ['iPhone 13', 'iPhone SE']){
    const page = await (await browser.newContext(devices[dev])).newPage();
    const errors = []; page.on('pageerror', e => errors.push(String(e)));
    await page.goto(origin + '/'); await page.waitForTimeout(300);
    await page.evaluate(async () => { session = {access_token: 'x', user: {id: 'u1', email: 'nick@grinyer.ca'}};
      state.me = {name: 'Nick Matsias', role: 'sales'}; state.jobs = await loadIndex(); state.job = null; state.view = 'jobs'; render(); });
    await page.evaluate(() => document.querySelector('[data-open="j1"] b').click()); await page.waitForSelector('.ccam-card');
    await page.click('[data-addop="1"]'); await page.waitForTimeout(400);
    let d = await dockAt(page);
    check(dev + ': the bar sits at the bottom of the screen', d.shown && Math.abs(d.bottom - d.vv) <= 1, d);
    await page.evaluate(() => window.scrollTo(0, 600)); await page.waitForTimeout(200);
    d = await dockAt(page);
    check(dev + ': and stays there scrolled down the door form', d.shown && Math.abs(d.bottom - d.vv) <= 1, d);
    const box = page.locator('#app input[type=text], #app input:not([type]), #app textarea').first();
    await box.focus(); await page.waitForTimeout(200);
    d = await dockAt(page);
    check(dev + ': while typing the bar is still shown (2.90, never hidden)', d.shown && Math.abs(d.bottom - d.h) <= 1, d);
    // the screen redrawn under a box that had the keyboard (2.89 left the bar hidden)
    await page.evaluate(() => render()); await page.waitForTimeout(1200);
    d = await dockAt(page);
    check(dev + ': after a redraw under the box it is shown at the bottom', d.shown && Math.abs(d.bottom - d.vv) <= 1, d);
    // a size box that keeps focus while the number pad is up
    await page.evaluate(() => { const i = document.createElement('input'); i.readOnly = true; i.id = 'ro'; document.getElementById('app').appendChild(i); i.focus(); dockHold(); });
    d = await dockAt(page);
    check(dev + ': a read only size box keeping focus does not hide it', d.shown && Math.abs(d.bottom - d.vv) <= 1, d);
    // keyboard up (screen shorter than the page): the bar stays at the page bottom, behind the keyboard, not over the form
    await box.focus().catch(() => {});
    await page.evaluate(() => { window.__vh = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(visualViewport), 'height'); const real = visualViewport.height; Object.defineProperty(visualViewport, 'height', {configurable: true, get: () => real - 300});
      const f = document.querySelector('#app input[type=text], #app input:not([type]), #app textarea'); if(f) f.focus(); dockHold(); });
    const kb = await page.evaluate(() => document.querySelector('.dock').style.transform);
    check(dev + ': with the keyboard up the bar is not moved up over the form', kb === '', kb);
    await page.evaluate(() => { delete visualViewport.height; });
    await page.evaluate(() => document.activeElement.blur()); await page.waitForTimeout(300);
    d = await dockAt(page);
    check(dev + ': done typing, it is back at the bottom', d.shown && Math.abs(d.bottom - d.vv) <= 1, d);
    // back from the camera with a one tap photo
    const [fc] = await Promise.all([page.waitForEvent('filechooser'), page.click('[data-ccam="door"][data-ccone]')]);
    await fc.setFiles(PHOTO); await page.waitForTimeout(1200);
    d = await dockAt(page);
    check(dev + ': after a photo it is still at the bottom', d.shown && Math.abs(d.bottom - d.vv) <= 1, d);
    // the page and the screen disagreeing (what iPhone does after the keyboard or camera)
    await page.evaluate(() => { document.activeElement && document.activeElement.blur(); window.__ih = Object.getOwnPropertyDescriptor(window, 'innerHeight'); const real = innerHeight;
      Object.defineProperty(window, 'innerHeight', {configurable: true, get: () => real - 300}); dockHold(); });
    const moved = await page.evaluate(() => document.querySelector('.dock').style.transform);
    check(dev + ': when the page and screen disagree the bar is moved back down to the screen bottom', moved === 'translateY(300px)', moved);
    await page.evaluate(() => { Object.defineProperty(window, 'innerHeight', window.__ih); }); await page.waitForTimeout(1200);
    d = await dockAt(page);
    check(dev + ': once they agree again it is back at the bottom, shown', d.shown && Math.abs(d.bottom - d.vv) <= 1, d);
    if(process.env.SHOTS){ await page.screenshot({path: process.env.SHOTS + '/dock-' + dev.replace(/ /g, '') + '.png'}); }
    check(dev + ': no script errors', errors.length === 0, errors);
  }
  await browser.close(); server.close();
  console.log(fails ? fails + ' FAILED' : 'ALL PASS');
  process.exit(fails ? 1 : 0);
})();
