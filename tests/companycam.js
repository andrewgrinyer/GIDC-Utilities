// Measurement app 2.87: CompanyCam, phase one.
//
//   node tests/companycam.js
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
const photos = () => calls.filter(c => c.action === 'photo');
async function shoot(page, action){
  const [fc] = await Promise.all([page.waitForEvent('filechooser'), page.click(action)]);
  await fc.setFiles(PHOTO);
  await page.waitForSelector('#ccam-sheet .ccam-shot');
}

(async () => {
  await new Promise(ok => server.listen(0, ok));
  origin = 'http://127.0.0.1:' + server.address().port;
  const browser = await chromium.launch();
  const page = await (await browser.newContext(devices['iPhone 13'])).newPage();
  const errors = []; page.on('pageerror', e => errors.push(String(e)));
  await page.goto(origin + '/'); await page.waitForTimeout(300);
  await page.evaluate(async () => { session = {access_token: 'x', user: {id: 'u1', email: 'nick@grinyer.ca'}};
    state.me = {name: 'Nick Matsias', role: 'sales'}; state.jobs = await loadIndex(); state.job = null; state.view = 'jobs'; render(); });

  // the job screen
  await page.click('[data-open="j1"]'); await page.waitForSelector('.ccam-card');
  await page.waitForTimeout(600);
  const made = calls.find(c => c.action === 'project');
  check('opening a job makes its CompanyCam project, by job id only', made && made.job === 'j1' && Object.keys(made).length === 2, made);
  if(process.env.SHOTS) await page.screenshot({path: process.env.SHOTS + '/job-screen.png'});
  check('the job screen has Exterior photo and Notable photos', await page.locator('[data-ccam="exterior"]:not([data-ccone])').count() === 1 && await page.locator('[data-ccam="notable"]').count() === 1);
  check('once linked it offers Open in CompanyCam', await page.locator('[data-ccam="open"]').count() === 1);
  check('a rep does not get Check rep emails', await page.locator('[data-ccam="users"]').count() === 0);
  check('no CompanyCam token or address anywhere in the page', !/companycam\.com\/v2|COMPANYCAM_TOKEN/.test(await page.content()));

  // exterior, two photos
  await shoot(page, '[data-ccam="exterior"]:not([data-ccone])');
  check('after a photo the sheet shows it, named Exterior', /Exterior/.test(await page.textContent('#ccam-sheet .sure-h')));
  const [fc2] = await Promise.all([page.waitForEvent('filechooser'), page.click('[data-ccam="another"]')]);
  await fc2.setFiles(PHOTO); await page.waitForSelector('#ccam-sheet .ccam-shot');
  await page.click('[data-ccam="done"]');
  await page.waitForFunction(() => !document.getElementById('ccam-sheet'));
  await page.waitForTimeout(1200);
  const ext = photos().filter(c => c.kind === 'exterior');
  check('More exterior photos: Keep, take another then Keep, done sends both', ext.length === 2, photos().map(c => c.kind));
  check('each is a JPEG with its job and label', ext.every(c => c.job === 'j1' && c.label === 'Exterior' && /^\/9j\//.test(c.image)), ext.map(c => [c.job, c.label, c.image.slice(0, 5)]));
  check('the button counts them', /Exterior photo\s*2/.test(await page.textContent('[data-ccam="exterior"][data-ccone]')));

  // 2.88, Andrew 8 Dec: Exterior photo is one tap, one photo, nothing to confirm
  let n1 = photos().length;
  const [fx] = await Promise.all([page.waitForEvent('filechooser'), page.click('[data-ccam="exterior"][data-ccone]')]);
  check('one tap Exterior photo shows no sheet before the camera', !(await page.$('#ccam-sheet')));
  await fx.setFiles(PHOTO); await page.waitForTimeout(1200);
  check('the photo is saved and sent with no confirm', !(await page.$('#ccam-sheet')) && photos().length === n1 + 1 && photos().pop().label === 'Exterior');
  check('there is a More exterior photos button too', /More exterior photos/.test(await page.textContent('.ccam-card')));

  // notable, with what it is
  await shoot(page, '[data-ccam="notable"]');
  await page.fill('#ccam-note', 'driveway stain');
  await page.click('[data-ccam="done"]'); await page.waitForTimeout(1200);
  const nb = photos().filter(c => c.kind === 'notable');
  check('a notable photo carries what it is', nb.length === 1 && nb[0].note === 'driveway stain' && nb[0].label === 'Notable', nb.map(c => [c.label, c.note]));

  // a door: retake leaves nothing behind
  await page.click('[data-addop="1"]'); await page.waitForTimeout(300);
  const opId = await page.evaluate(() => { const op = state.job.openings[0]; op.location = 'Master Bedroom'; render(); return op.id; });
  const num = await page.evaluate(() => state.job.openings[0].number);
  if(!(await page.$('[data-ccam="door"]:not([data-ccone])'))) await page.click('[data-toggle="' + opId + '"]');
  await shoot(page, '[data-ccam="door"]:not([data-ccone])');
  if(process.env.SHOTS) await page.screenshot({path: process.env.SHOTS + '/door-photo.png'});
  const [fc3] = await Promise.all([page.waitForEvent('filechooser'), page.click('[data-ccam="discard"]')]);
  await fc3.setFiles(PHOTO); await page.waitForSelector('#ccam-sheet .ccam-shot');
  await page.click('[data-ccam="done"]'); await page.waitForTimeout(1200);
  const door = photos().filter(c => c.kind === 'door');
  check('a More photos door photo is named with the opening number and location', door.length === 1 && door[0].label === 'Opening ' + num + ' Master Bedroom', door.map(c => c.label));
  // 2.88: the door's one tap Photo
  n1 = photos().length;
  const [fd] = await Promise.all([page.waitForEvent('filechooser'), page.click('[data-ccam="door"][data-ccone]')]);
  await fd.setFiles(PHOTO); await page.waitForTimeout(1200);
  check('one tap door Photo saves one photo named for the opening, no confirm', !(await page.$('#ccam-sheet')) &&
    photos().length === n1 + 1 && photos().pop().label === 'Opening ' + num + ' Master Bedroom', photos().map(c => c.label));
  check('the door has Photo to CompanyCam and More photos', /Photo to CompanyCam/.test(await page.textContent('#op-' + opId)) && /More photos/.test(await page.textContent('#op-' + opId)));

  // no location: number only
  await page.evaluate(() => { state.job.openings[0].location = ''; render(); });
  await shoot(page, '[data-ccam="door"]:not([data-ccone])');
  await page.click('[data-ccam="done"]'); await page.waitForTimeout(1200);
  check('with no location it is the opening number alone', photos().filter(c => c.kind === 'door').pop().label === 'Opening ' + num, photos().map(c => c.label));
  check('the door number did not change', await page.evaluate(() => state.job.openings[0].number) === num);

  // a closet
  await page.evaluate(() => { const job = state.job; closetsOf(job).push({id: 'c1', number: 2, location: 'Walk In', shape: 'reach', pts: [], dims: {}});
    state.view = 'closets'; state.clOpen = 'c1'; render(); });
  let cb = await page.$('[data-ccam="closet"]:not([data-ccone])');
  if(!cb){ await page.click('[data-cl="toggle"][data-cid="c1"]'); cb = await page.$('[data-ccam="closet"]:not([data-ccone])'); }
  check('an open closet has a Photos button', !!cb);
  if(cb){ await shoot(page, '[data-ccam="closet"]:not([data-ccone])'); await page.click('[data-ccam="done"]'); await page.waitForTimeout(1200);
    check('a closet photo is named Closet 2 Walk In', photos().filter(c => c.kind === 'closet').pop().label === 'Closet 2 Walk In', photos().map(c => c.label)); }

  // no signal: the photo waits on the phone and goes later
  await page.evaluate(() => { state.view = 'job'; render(); });
  down = true; const before = photos().length;
  await shoot(page, '[data-ccam="exterior"]:not([data-ccone])'); await page.click('[data-ccam="done"]'); await page.waitForTimeout(1200);
  check('a failed send keeps the photo waiting', await page.evaluate(async () => (await ccamAll()).length) === 1);
  check('and says so on the job screen', /1 photo waiting to send/.test(await page.textContent('#ccam-line')), await page.textContent('#ccam-line'));
  down = false; await page.evaluate(() => { clearTimeout(ccamState.timer); return ccamSend(); }); await page.waitForTimeout(600);
  check('it goes when CompanyCam can be reached', await page.evaluate(async () => (await ccamAll()).length) === 0 && photos().length === before + 2);

  // Andrew 8 Dec: no cell or wifi at all. Photos are kept on the phone, counted on every screen, and go by themselves
  const ctx = page.context(); const n0 = photos().length;
  await ctx.setOffline(true);
  await shoot(page, '[data-ccam="exterior"]:not([data-ccone])');
  await page.click('[data-ccam="done"]'); await page.waitForTimeout(800);
  check('with no signal the photo is kept on the phone', await page.evaluate(async () => (await ccamAll()).length) >= 1 && photos().length === n0);
  check('a count shows that it is waiting', /saved on this phone, sending when there is signal/.test(await page.textContent('#ccam-badge')), await page.textContent('#ccam-badge').catch(() => ''));
  await page.evaluate(() => { state.view = 'jobs'; render(); });
  check('the count stays on the job list too', !!(await page.$('#ccam-badge')));
  // closed and opened again while CompanyCam still cannot be reached
  down = true; await ctx.setOffline(false);
  await page.reload(); await page.waitForTimeout(300);
  await ctx.setOffline(true);
  await page.evaluate(async () => { session = {access_token: 'x', user: {id: 'u1', email: 'nick@grinyer.ca'}};
    state.me = {name: 'Nick Matsias', role: 'sales'}; state.jobs = []; state.view = 'jobs'; render(); ccamState.waiting = (await ccamAll()).length; ccamPaint(); });
  check('the photo is still there after the app is closed and opened', await page.evaluate(async () => (await ccamAll()).length) >= 1);
  down = false; await ctx.setOffline(false); await page.waitForTimeout(1500);
  check('when signal returns it sends by itself, named', await page.evaluate(async () => (await ccamAll()).length) === 0 &&
    photos().length > n0 && photos().slice(n0).every(c => c.label === 'Exterior' && c.job === 'j1'), photos().slice(n0).map(c => c.label));
  check('and the count goes away', !(await page.$('#ccam-badge')));
  await page.evaluate(async () => { state.jobs = await loadIndex(); state.view = 'jobs'; render(); });

  // an old job opened to look at does not make a project
  const nProj = calls.filter(c => c.action === 'project').length;
  await page.evaluate(() => { ccamProj('j2', null); state.view = 'jobs'; render(); });
  await page.click('[data-open="j2"]'); await page.waitForSelector('.ccam-card'); await page.waitForTimeout(600);
  check('an old job opened to look at makes no project', calls.filter(c => c.action === 'project' && c.job === 'j2').length === 0 && calls.filter(c => c.action === 'project').length === nProj);

  // an administrator gets the email check
  await page.evaluate(() => { state.me = {name: 'Andrew Grinyer', role: 'admin'}; render(); });
  await page.click('[data-ccam="users"]'); await page.waitForSelector('#ccam-users');
  check('Check rep emails lists who does not match', /1 login has no CompanyCam user/.test(await page.textContent('#ccam-users')) && /no match/.test(await page.textContent('#ccam-users')));
  await page.click('#ccam-users [data-ccam="close"]');

  // nobody else sees it
  await page.evaluate(() => { state.me = {name: 'Shop', role: 'manufacturing'}; render(); });
  check('a login that does not measure sees no CompanyCam buttons', !(await page.$('.ccam-card')) && !(await page.$('[data-ccam]')));

  check('no sideways scroll on a phone', await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1));
  check('no script errors', errors.length === 0, errors);
  await browser.close(); server.close();
  console.log(fails ? fails + ' FAILED' : 'ALL PASS');
  process.exit(fails ? 1 : 0);
})();
