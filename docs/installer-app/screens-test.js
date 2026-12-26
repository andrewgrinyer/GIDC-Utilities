// Installer app screen test (Tools 3.113). Serves tools-site and dealer-portal
// from this repo, answers every Supabase call with SAMPLE data (made up
// customers), walks the screens and saves pictures. Never talks to Supabase.
//   node docs/installer-app/screens-test.js <out folder>
const { chromium } = require('playwright');
const http = require('http'), fs = require('fs'), path = require('path');
const ROOT = path.resolve(__dirname, '../..'), OUT = process.argv[2] || '/tmp/installer-shots';
fs.mkdirSync(OUT, { recursive: true });
const types = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.png': 'image/png', '.jpg': 'image/jpeg', '.json': 'application/json' };
function serve(dir, port) {
  return new Promise((ok) => http.createServer((q, r) => {
    let p = decodeURIComponent(q.url.split('?')[0]); if (p.endsWith('/')) p += 'index.html';
    const f = path.join(dir, p);
    fs.readFile(f, (e, b) => { if (e) { r.writeHead(404); r.end(); return; } r.writeHead(200, { 'Content-Type': types[path.extname(f)] || 'application/octet-stream' }); r.end(b); });
  }).listen(port, ok));
}
const today = new Date(); const ymd = (d) => d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0');
const D = ymd(today);
const J = [
  { appt_id: 1, day: D, starts_at: D + 'T08:30:00', minutes: 150, truck: 'GMC 2', kind: 'Install', access_order_id: 5210, order_no: '25123', client: 'Thompson, J', first_name: 'J', last_name: 'Thompson', address: '14 Sample Cres', city: 'Waterloo', phone: '519 555 0101', email: 'sample@example.com', notes: 'Side door, dog in the house. Remove old mirror bypass in primary closet.', team: 'Mike, Dan', doors: 4 },
  { appt_id: 2, day: D, starts_at: D + 'T11:45:00', minutes: 180, truck: 'GMC 2', kind: 'Install', access_order_id: 5211, order_no: '25130', client: 'Patel, R', first_name: 'R', last_name: 'Patel', address: '88 Example St', city: 'Kitchener', phone: '519 555 0102', email: '', notes: '', team: 'Mike', doors: 2 },
  { appt_id: 3, day: D, starts_at: D + 'T15:45:00', minutes: 75, truck: 'GMC 2', kind: 'Revisit', access_order_id: null, order_no: '', client: 'Chen, M', address: '5 Placeholder Rd', city: 'Guelph', phone: '', email: '', notes: 'Adjust bifold that rubs', team: 'Mike', doors: null },
];
const P = (id, pos) => ({ id, position: pos, style: '5 Panel Shaker' });
const ORDERS = {
  5210: { header: { order_id: 5210, order_no: '25123', client: 'Thompson, J' }, job: { closets: 0 },
    doors: [
      { id: 9001, opening: '1', location: 'Main Bath', type_id: 1, type: 'Single Swing', qty: 1, colour: 'Pure White', open_w: 32, open_h: 80, order_w: 30, order_h: 80, core: 'SC', thick: '1 3/8 "', handle_type: 'Lever', swing: 'LI', note: 'Hinge side tight to the wall',
        sheet: { product: 'Elmira Interior Door', handle: 'Collins Lever', handle_style: 'Passage', handle_finish: 'Chrome', DoorHingeQuantity: 3, DoorHingeSize: '3.5"', DoorHingeRadius: 'Square' }, jamb: true, jamb_thick: '4 9/16', panels: [P(15001, 'A')] },
      { id: 9004, opening: '4', location: 'Front Hall', type_id: 3, type: 'BiFold', qty: 2, colour: 'Pure White', open_w: 48, open_h: 80.5, cut_w: 11.75, cut_h: 79, panels: [P(15004, 'A'), P(15005, 'B'), P(15006, 'C'), P(15007, 'D')] },
      { id: 9006, opening: '6', location: 'Primary Closet', type_id: 4, type: 'ByPass', qty: 2, colour: 'Pure White', open_w: 72, open_h: 82, cut_w: 37, cut_h: 80, handle_type_id: 6, handle_type: 'Finger Pull Round', valance: 72, bump_stops: true, bump_l: 81.25, bump_r: 81.25, floor_strip: false, overlap: '1"',
        sheet: { product: 'Bypass Door', frame: 'Matte Black', insert_type: 'Mirror', insert: 'Clear', DoorTrackNumber: 1, DoorTrackLength: 72, DoorFloorGuideNumber: 1, DoorFingerPullNumber: 2, DoorRollerSetNumber: 2, DoorAddPine: true }, panels: [P(15008, 'A'), P(15009, 'B')] },
      { id: 9007, opening: '7', location: 'Office', type_id: 3, type: 'BiFold', qty: 1, colour: 'Pure White', open_w: 24, open_h: 80.5, cut_w: 11.75, cut_h: 79, panels: [P(15010, 'A'), P(15011, 'B')] },
    ],
    picks: [
      { line_key: '5210|hinge|3.5" square|satin nickel', item_key: 'hinge|3.5" square|satin nickel', kind: 'Hinges', item: '3.5" Square Hinge', colour: 'Satin Nickel', qty: 3, doors: ['1'] },
      { line_key: '5210|handle|collins|chrome', item_key: 'handle|collins|chrome', kind: 'Handles', item: 'Collins Lever', colour: 'Chrome', qty: 1, doors: ['1'] },
      { line_key: '5210|track|72|', item_key: 'track|72|', kind: 'Tracks', item: 'Bypass Track 72"', colour: '', qty: 1, doors: ['6'] },
    ] },
  5211: { header: { order_id: 5211, order_no: '25130', client: 'Patel, R' }, job: { closets: 2 },
    doors: [{ id: 9101, opening: '1', location: 'Primary', type_id: 4, type: 'ByPass', qty: 3, colour: 'Black', open_w: 96, open_h: 80, cut_w: 33, cut_h: 79, handle_type_id: 6, valance: 96, bump_stops: true, bump_l: 79.25, bump_r: 79.25, floor_strip: true, panels: [P(15101, 'A'), P(15102, 'B'), P(15103, 'C')] }],
    picks: [{ line_key: '5211|floor_guide|bypass|black', item_key: 'floor_guide|bypass|black', kind: 'Floor Guides', item: 'Bypass Floor Guide', colour: 'Black', qty: 2, doors: ['1'] }] },
};
const state = { tc: [], myday: null, loads: [], events: [], photos: [], signoffs: [], n: 1 };
function day(t) {
  t = t || 'GMC 2';
  return { day: D, truck: t, me: 'Mike Sample', manager: true, trucks: [{ truck: 'GMC 1', jobs: 2 }, { truck: 'GMC 2', jobs: 3, invited: 3 }, { truck: 'Ford', unit: 'Isuzu', jobs: 1 }, { truck: 'Muffin', jobs: 0 }],
    myday: state.myday, jobs: J, calendar: 'GMC 2', by_invite: true, loads: state.loads, events: state.events, photos: state.photos, signoffs: state.signoffs, position: null, closets: [{ order_id: 5210, name: 'Closet Design Thompson.pdf', path: '5210/abc-Closet.pdf', checked_at: new Date(Date.now() - 4 * 60000).toISOString() }],
    invoices: [{ order_id: 5210, qbo_id: '777', number: '1291', total: 4980.5, balance: 1240, saved_at: D + 'T06:00:00Z' }] };
}
async function routes(page) {
  await page.route('https://baakegbtuygtldksmant.supabase.co/**', async (route) => {
    const u = route.request().url(), body = route.request().postDataJSON ? (() => { try { return route.request().postDataJSON(); } catch { return {}; } })() : {};
    const j = (x, s = 200) => route.fulfill({ status: s, contentType: 'application/json', body: JSON.stringify(x) });
    if (u.includes('/rest/v1/profiles')) return j([{ id: 'u1', name: 'Mike Sample', role: 'admin', active: true, measure_tech: false }]);
    if (u.includes('/rpc/installer_day')) return j(day(body.p_truck));
    if (u.includes('/rpc/installer_set_day')) { const was = state.myday; state.myday = { day: D, truck: body.p_truck, switched_from: was && was.truck !== body.p_truck ? was.truck : null, confirmed_at: body.p_confirm ? new Date().toISOString() : (was && was.truck === body.p_truck ? was.confirmed_at : null) }; return j(state.myday); }
    if (u.includes('/rpc/order_detail')) return j(ORDERS[body.p_order] || {});
    if (u.includes('/rpc/install_load_scan')) { const r = { id: state.n++, appt_id: body.p_appt, item: body.p_item, qty: body.p_qty, at: new Date().toISOString() }; state.loads.push(r); return j(r); }
    if (u.includes('/rpc/hw_code_match')) return j(body.p_code === 'G:00012345678905' ? { item_key: 'hinge|3.5" square|satin nickel', pack_qty: 2, title: 'Hinge 2 pack' } : null);
    if (u.includes('/rpc/install_event')) { const r = { id: state.n++, appt_id: body.p_appt, kind: body.p_kind, at: new Date().toISOString(), detail: {} }; state.events.push(r); return j(r); }
    if (u.includes('/rpc/install_office')) return j({ day: D, trucks: [], days: [{ truck: 'GMC 2', installer: 'Mike Sample', confirmed_at: new Date().toISOString(), odometer: 84512 }, { truck: 'Ford', installer: 'Sam Sample', confirmed_at: new Date().toISOString() }],
      jobs: J.concat([{ appt_id: 9, truck: 'Ford', starts_at: D + 'T09:00:00', client: 'Lee, K', city: 'Cambridge' }, { appt_id: 10, truck: 'GMC 1', starts_at: D + 'T10:00:00', client: 'Singh, A', city: 'Guelph' }]),
      loads: [{ truck: 'GMC 2', qty: 14 }], events: [{ id: 50, appt_id: 2, truck: 'GMC 2', kind: 'late', detail: { minutes: 25, note: 'Bypass track had to be shimmed' }, at: new Date().toISOString() }, { id: 51, truck: 'Ford', kind: 'checklist_problem', detail: { items: ['Lights And Signals Work'], note: 'Rear signal light out' }, who: 'Sam Sample', at: new Date().toISOString() }],
      photos: [], signoffs: [{ appt_id: 1, paid_in_full: true, signed_at: new Date().toISOString() }] });
    if (u.includes('/functions/v1/installer')) {
      if (body.action === 'closet') return j({ url: 'https://files.test/closet.pdf' });
      if (body.action === 'no_jobs') { state.nojobs = (state.nojobs || 0) + 1; return j({ ok: true }); }
      if (body.action === 'truck_change') { state.tc.push(body.from + '>' + body.to); return j({ ok: true, emailed: true }); }
      if (body.action === 'eta') return j({ ok: true, map: 'google', legs: body.legs.map((l, i) => ({ seconds: [38, 22, 31][i % 3] * 60, meters: 30000, traffic: true })) });
      if (body.action === 'positions') return j({ ok: true, titan: 'on', trucks: [{ truck: 'GMC 1', lat: 43.55, lng: -80.25 }, { truck: 'GMC 2', lat: 43.47, lng: -80.52, located_at: new Date().toISOString(), odometer_km: 263324.88, odometer_at: new Date(Date.now() - 3600000).toISOString() }, { truck: 'Ford', lat: 43.36, lng: -80.31 }, { truck: 'Muffin', lat: null }] });
      if (body.action === 'photo') { state.photos.push({ appt_id: body.appt, door_no: body.door, side: body.side }); return j({ ok: true }); }
      if (body.action === 'signoff') { state.signoffs.push({ appt_id: body.appt, signed_at: new Date().toISOString(), paid_in_full: body.paid_in_full }); return j({ ok: true }); }
      if (body.action === 'on_way') { state.events.push({ id: state.n++, appt_id: body.appt, kind: 'on_way', at: new Date().toISOString() }); return j({ ok: true, emailed: true }); }
      return j({ ok: true });
    }
    if (u.includes('/functions/v1/install-track')) return j({ status: 'on_way', first: 'J', truck: { lat: 43.47, lng: -80.52, at: new Date().toISOString() }, minutes: 14 });
    return j({});
  });
  await page.route('https://files.test/**', (r) => r.fulfill({ status: 200, contentType: 'application/pdf', headers: { 'Access-Control-Allow-Origin': '*' }, body: fs.readFileSync(path.join(ROOT, 'measurement-app/closet-installation-details-paint.pdf')) }));
  await page.route('https://tile.openstreetmap.org/**', (r) => r.fulfill({ status: 200, contentType: 'image/png', body: fs.readFileSync(path.join(ROOT, 'tools-site/icon-192.png')) }));
}
(async () => {
  await serve(path.join(ROOT, 'tools-site'), 8781); await serve(path.join(ROOT, 'dealer-portal'), 8782);
  const b = await chromium.launch();
  const ctx = await b.newContext({ viewport: { width: 400, height: 860 }, deviceScaleFactor: 2, hasTouch: true });
  await ctx.addInitScript(() => { localStorage.setItem('gidc:session', JSON.stringify({ access_token: 'x', refresh_token: 'y', user: { id: 'u1', email: 'mike@example.com' } })); window.open = () => null; });
  const page = await ctx.newPage(); await routes(page);
  const errs = []; page.on('pageerror', (e) => errs.push(e.message)); page.on('console', (m) => { if (m.type() === 'error') errs.push(m.text()); });
  const shot = async (n) => { await page.waitForTimeout(400); await page.screenshot({ path: `${OUT}/${n}.png`, fullPage: true }); };
  await page.goto('http://localhost:8781/installer/'); await page.waitForSelector('.trucks'); await shot('01-start-my-day');
  for (const k of ['tires', 'oil', 'lights', 'washer', 'brush', 'dash', 'straps']) await page.click(`[data-v="${k}"][data-val="ok"]`);
  for (const k of ['materials', 'battery', 'paint', 'cleaner', 'visa', 'floor', 'vacuum', 'spares', 'firstaid']) await page.click(`[data-c="${k}"]`);
  for (const k of ['jobs', 'ppe', 'lift', 'ladder', 'tools', 'dust', 'winter', 'drive', 'emerg']) await page.click(`[data-tb="${k}"]`);
  for (const n of await page.$$eval('[data-crew]', els => els.map(e => e.getAttribute('data-crew')))) await page.click(`[data-crew="${n}"]`);
  await page.fill('#odo', '84512'); await shot('02-start-checklist-done');
  // Ford: full Schedule 1 daily inspection, one minor defect, then a major one blocks the day
  await page.click('[data-truck="Ford"]'); await page.waitForSelector('[data-s1="1"]');
  for (let n = 1; n <= 23; n++) { const na = await page.$(`[data-s1="${n}"][data-val="na"]`); await page.click(na ? `[data-s1="${n}"][data-val="na"]` : `[data-s1="${n}"][data-val="none"]`); }
  await page.click('[data-s1="14"][data-val="minor"]'); await page.click('[data-s1d="14|minor|0"]');
  await page.fill('#plate', 'AB12345'); await page.fill('#loc', 'Waterloo'); await page.fill('#odo', '201330');
  await page.click('[data-c="s1_sign"]'); await shot('02b-ford-schedule1-minor');
  await page.click('#s1copy'); await shot('02c-ford-schedule1-list'); await page.click('#s1close');
  const mj = await page.$('[data-s1="17"][data-val="major"]'); await mj.click(); await page.click('[data-s1d="17|major|0"]'); await shot('02d-ford-major-blocks');
  await page.click('[data-truck="GMC 2"]'); await page.waitForSelector('[data-v="tires"]');
  for (const k of ['tires', 'oil', 'lights', 'washer', 'brush', 'dash', 'straps']) await page.click(`[data-v="${k}"][data-val="ok"]`);
  await page.fill('#odo', '84512');
  await page.click('#confirm'); await page.waitForSelector('.leave'); await shot('03-today');
  await page.click('[data-go="#load"]'); await page.waitForSelector('#scanIn');
  for (const c of ['15001', '15004', '15005', '15006', '15007', '9006V', '9006L']) { await page.fill('#scanIn', c); await page.press('#scanIn', 'Enter'); await page.waitForTimeout(150); }
  await page.fill('#scanIn', '012345678905'); await page.press('#scanIn', 'Enter'); await page.waitForTimeout(200);
  await shot('04-loading');
  // load the rest so the trucks can leave
  for (const c of ['9006R', '15008', '15009', '15010', '15011', '15101', '15102', '15103', '9101V', '9101L', '9101R', '9101F']) { await page.fill('#scanIn', c); await page.press('#scanIn', 'Enter'); await page.waitForTimeout(120); }
  state.loads.push({ id: 900, appt_id: 1, item: '5210|hinge|3.5" square|satin nickel', qty: 1 }, { id: 901, appt_id: 1, item: '5210|handle|collins|chrome', qty: 1 }, { id: 902, appt_id: 1, item: '5210|track|72|', qty: 1 }, { id: 903, appt_id: 2, item: '5211|floor_guide|bypass|black', qty: 2 });
  await page.evaluate(() => history.back()); await page.waitForTimeout(300);
  await page.goto('http://localhost:8781/installer/#job/1'); await page.reload(); await page.waitForSelector('.dt'); await shot('05-job');
  await page.click('[data-go="#layout/1/9006"]'); await page.waitForSelector('.draw svg'); await shot('06-layout-bypass');
  await page.goto('http://localhost:8781/installer/#layout/1/9001'); await page.waitForSelector('.fs'); await shot('06b-door-detail-swing');
  const dt = await page.textContent('.wrap');
  console.log('door detail has build sheet fields:', /Collins Lever/.test(dt) && /Door Style/.test(dt) && /Pure White/.test(dt) && !/Elmira|Product/.test(dt) && /Chrome/.test(dt) && /Hinge Qty/.test(dt) && /Solid Core/.test(dt) && /Hinge side tight/.test(dt) ? 'PASS' : 'FAIL');
  await page.goto('http://localhost:8781/installer/#job/1'); await page.waitForSelector('[data-inv]');
  const jt = await page.textContent('.wrap');
  await page.click('[data-orderpop]'); await page.waitForSelector('#orderPop iframe'); await page.waitForTimeout(1500); await shot('61-view-order-popup');
  const popSrc = await page.$eval('#orderPop iframe', f => f.getAttribute('src'));
  await page.click('#orderPopX'); const popGone = !(await page.$('#orderPop'));
  console.log('view order pop up:', /\/orders\/#o=5210$/.test(popSrc) && popGone ? 'PASS' : 'FAIL', popSrc);
  await page.click('[data-closet]'); await page.waitForSelector('#closetPages canvas', { timeout: 20000 }); await page.waitForTimeout(1500);
  const band = await page.$eval('#closetPop', (d) => d.textContent);
  await page.screenshot({ path: `${OUT}/62-closet-draft.png` });
  console.log('closet draft:', /Draft Copy\. Checked Against The Job Folder 4 Minutes Ago\. Confirm With The Job Folder Before Measuring Or Installing\./.test(band) ? 'PASS' : 'FAIL', band.slice(0, 160));
  await page.click('#closetX');
  console.log('job shows hardware colours + invoice:', /Satin Nickel/.test(jt) && /5 Panel Shaker/.test(jt) && !/Elmira/.test(jt) && /Invoice 1291/.test(jt) && /\$1,240\.00/.test(jt) ? 'PASS' : 'FAIL');
  await page.goto('http://localhost:8781/installer/#layout/1/9004'); await page.waitForSelector('.draw svg'); await shot('07-layout-bifold-double');
  await page.goto('http://localhost:8781/installer/#layout/2/9101'); await page.waitForSelector('.draw svg'); await shot('08-layout-bypass-3-door');
  await page.goto('http://localhost:8781/installer/#job/1'); await page.waitForSelector('#leave'); await page.click('#leave'); await page.waitForSelector('#arrived'); await shot('09-job-on-the-way');
  await page.click('#arrived'); await page.waitForTimeout(300);
  const jpg = path.join(OUT, 'door.jpg');
  await page.evaluate(() => { const c = document.createElement('canvas'); c.width = 300; c.height = 400; const g = c.getContext('2d'); g.fillStyle = '#e9e3d6'; g.fillRect(0, 0, 300, 400); g.fillStyle = '#fff'; g.fillRect(90, 40, 120, 320); window.__jpg = c.toDataURL('image/jpeg', .8); });
  fs.writeFileSync(jpg, Buffer.from((await page.evaluate(() => window.__jpg)).split(',')[1], 'base64'));
  // ARRIVAL CHECKLIST (Andrew 24 Dec): introduction, work review, tour, existing damage photos, before any work
  const noDoneYet = !(await page.$('[data-go="#done/1"]'));
  await page.click('[data-go="#arrive/1"]'); await page.waitForSelector('[data-ac]');
  const arDis0 = await page.$eval('#arriveDone', b => b.disabled);
  for (const k of ['intro', 'review', 'tour', 'damage']) await page.click(`[data-ac="${k}"]`);
  const arDis1 = await page.$eval('#arriveDone', b => b.disabled);
  await page.fill('#dmgNote', 'Scuff on hall wall beside door 2');
  { const [fc] = await Promise.all([page.waitForEvent('filechooser'), page.click('#dmgShot')]); await fc.setFiles(jpg); await page.waitForTimeout(600); }
  await shot('60-arrival-checklist');
  const dmg = state.photos.filter(p => p.side === 'damage' && p.door_no === 'D1').length;
  const arDis2 = await page.$eval('#arriveDone', b => b.disabled);
  await page.click('#arriveDone'); await page.waitForSelector('[data-go="#done/1"]');
  console.log('arrival checklist:', noDoneYet && arDis0 && arDis1 && dmg === 1 && !arDis2 && state.events.some(e => e.kind === 'arrival_check') ? 'PASS' : 'FAIL', noDoneYet, arDis0, arDis1, dmg, arDis2);
  await page.click('[data-go="#done/1"]'); await page.waitForSelector('[data-dc]');
  for (const k of ['operate', 'gaps', 'touchup']) await page.click(`[data-dc="${k}"]`);
  // three of eight photos: through the file picker with a small JPEG
  for (const k of ['1|1|outside', '1|1|inside', '1|4|outside']) {
    const [fc] = await Promise.all([page.waitForEvent('filechooser'), page.click(`[data-shot="${k}"]`)]); await fc.setFiles(jpg); await page.waitForTimeout(500);
  }
  await shot('10-completion-photos');
  state.photos.push(...['4|inside', '6|outside', '6|inside', '7|outside', '7|inside'].map((x) => ({ appt_id: 1, door_no: x.split('|')[0], side: x.split('|')[1] })));
  await page.click('[data-dc="clean"]'); await page.goto('http://localhost:8781/installer/#sign/1'); await page.reload(); await page.waitForSelector('#sigc');
  await page.click('[data-st="complete"]'); await page.click('[data-st="care"]'); await page.click('[data-st="photos"]'); await page.click('[data-pm="etransfer"]'); await page.waitForSelector('#proofBtn');
  await page.screenshot({ path: `${OUT}/11a-etransfer-needs-proof.png`, fullPage: true });
  console.log('e transfer needs proof:', await page.locator('#proofBtn').count() === 1 ? 'PASS' : 'FAIL');
  await page.click('[data-pm="visa"]'); await page.fill('#amt', '1240.00'); await page.click('[data-st="paid"]');
  await page.evaluate(() => window.scrollTo(0, 9999)); await page.waitForTimeout(300);
  const box = await page.locator('#sigc').boundingBox();
  await page.mouse.move(box.x + 30, box.y + 50); await page.mouse.down();
  for (let i = 0; i < 30; i++) await page.mouse.move(box.x + 30 + i * 9, box.y + 50 + Math.sin(i / 2) * 20);
  await page.mouse.up();
  await shot('11-sign-off');
  await page.click('#signoff'); await page.waitForSelector('.leave'); await shot('12-today-after-job-1');
  // TRUCK SWITCH partway through the day (Andrew 23 Dec): jobs must not change
  const ids = async () => { await page.evaluate(() => { location.hash = '#today'; }); await page.waitForTimeout(400);
    const r = await page.$$eval('[data-go^="#job/"]', els => [...new Set(els.map(e => e.getAttribute('data-go')))].join(','));
    await page.evaluate(() => { location.hash = '#start'; }); await page.waitForSelector('.trucks'); return r; };
  const before = await ids();
  await page.evaluate(() => { location.hash = '#start'; }); await page.waitForSelector('.trucks');
  await page.click('[data-truck="Ford"]'); await page.waitForSelector('[data-s1="1"]'); await page.waitForTimeout(300);
  await shot('12b-switched-to-ford-mid-day'); const onFord = await ids();
  await page.click('[data-truck="GMC 2"]'); await page.waitForSelector('[data-v="tires"]'); await page.waitForTimeout(300);
  const back = await ids();
  console.log('switch test: jobs before', before, 'on Ford', onFord, 'back on GMC 2', back, 'emails', state.tc.join(' '),
    before === onFord && onFord === back ? 'PASS' : 'FAIL');
  // re-check GMC 2 and lock the day again for the late test
  for (const k of ['tires', 'oil', 'lights', 'washer', 'brush', 'dash', 'straps']) await page.click(`[data-v="${k}"][data-val="ok"]`);
  await page.fill('#odo', '84530'); await page.click('#confirm'); await page.waitForSelector('.leave');
  // running late: the clock pushed past Job 2's start
  await page.evaluate(() => { const real = Date.now; const t = new Date(); t.setHours(11, 52, 0, 0); const off = +t - real(); Date.now = () => real() + off; const R = Date; window.Date = class extends R { constructor(...a) { if (a.length) super(...a); else super(R.now()); } static now() { return R.now(); } }; });
  await page.evaluate(() => { const e = new Event('visibilitychange'); document.dispatchEvent(e); });
  // a sign in on no invite list: no fallback schedule, office told
  const nj = await ctx.newPage(); await routes(nj);
  await nj.route('**/rpc/installer_day', r => r.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify({ ...day('GMC 1'), me: 'New Person', jobs: [], by_invite: false, day_jobs: 3, calendar: null }) }));
  await nj.goto('http://localhost:8781/installer/#today'); await nj.waitForSelector('.leave'); await nj.waitForTimeout(500);
  await nj.screenshot({ path: `${OUT}/12c-no-installs-found.png` });
  console.log('no jobs test:', (await nj.textContent('.leave')).includes('No Installs Found') ? 'PASS' : 'FAIL', 'office told:', state.nojobs || 0);
  await nj.close();
  // MANAGER VIEW (Andrew 23 Dec): pick a truck, see the team, open one, nothing saved
  const mg = await ctx.newPage(); await routes(mg); mg.on('pageerror', (e) => errs.push(e.message));
  const writes = [], modes = [];
  const iso = (h, m) => { const d = new Date(); d.setHours(h, m, 0, 0); return d.toISOString(); };
  const mikeDay = { ...day('GMC 2'), me: 'Mike Sample', mode: null, manager: true,
    myday: { day: D, truck: 'GMC 2', confirmed_at: iso(7, 12), odometer: 84512, checklist: { truck: 'GMC 2', onTruck: { jobs: true, ppe: true, lift: true, materials: true }, vehicle: { tires: 'ok', oil: 'ok', lights: 'ok' },
      toolbox: { topics: ['Lifting Doors Safely'], crew: [{ name: 'Mike Sample', at: iso(7, 5) }, { name: 'Dan Sample', at: iso(7, 6) }] } } },
    loads: [{ id: 1, appt_id: 1, item: 'door|15001', qty: 1, at: iso(7, 20), who: 'Dan Sample' }, { id: 2, appt_id: 1, item: 'door|15004', qty: 1, at: iso(7, 21), who: 'Mike Sample' }],
    events: [{ id: 7, appt_id: 1, kind: 'on_way', at: iso(7, 58), who: 'Mike Sample' }, { id: 8, appt_id: 1, kind: 'arrived', at: iso(8, 27), who: 'Mike Sample' }, { id: 9, appt_id: 1, kind: 'arrival_check', at: iso(8, 35), who: 'Mike Sample', detail: { no_damage: true } }],
    photos: [{ appt_id: 1, door_no: '1', side: 'inside', at: iso(9, 40), who: 'Dan Sample' }], signoffs: [] };
  const danDay = { ...mikeDay, me: 'Dan Sample', jobs: [J[0]], myday: { day: D, truck: 'GMC 1', switched_from: 'GMC 2', switched_at: iso(7, 30), confirmed_at: null, checklist: {} }, events: [], loads: [], photos: [] };
  const tv = { day: D, truck: 'GMC 2', trucks: [{ truck: 'GMC 1' }, { truck: 'GMC 2' }, { truck: 'Ford', unit: 'Isuzu' }, { truck: 'Muffin' }],
    calendar: J.map((x) => ({ appt_id: x.appt_id, client: x.client, starts_at: x.starts_at, team: x.team })),
    team: [{ id: 'u2', name: 'Dan Sample', scheduled: 'GMC 2', driving: 'GMC 1', switched_from: 'GMC 2', switched_at: iso(7, 30), app: { ...danDay, progress: {} } },
           { id: 'u1', name: 'Mike Sample', scheduled: 'GMC 2', driving: 'GMC 2', confirmed_at: iso(7, 12), progress_at: iso(10, 2), app: { ...mikeDay, progress: { 1: { gaps: iso(9, 50), touchup: iso(10, 2) } } } }] };
  await mg.route('https://baakegbtuygtldksmant.supabase.co/**', async (route) => {
    const u = route.request().url(); let body = {}; try { body = route.request().postDataJSON() || {}; } catch {}
    const j = (x) => route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(x) });
    if (u.includes('/rpc/install_truck_view')) return j(tv);
    if (u.includes('/rpc/install_mode_set')) { modes.push(body.p_mode); return j(body.p_mode); }
    if (u.includes('/rpc/installer_day')) return j({ ...day('GMC 2'), manager: true, myday: null, jobs: [] });
    if (/rpc\/(installer_set_day|install_load_scan|install_load_undo|install_event|install_progress_save)/.test(u) || (u.includes('/functions/v1/installer') && !['eta', 'closet', 'positions'].includes(body.action))) { writes.push(u.split('/').pop() + ' ' + (body.action || '')); return j({}); }
    return route.fallback();
  });
  const mshot = async (n) => { await mg.waitForTimeout(450); await mg.screenshot({ path: `${OUT}/${n}.png`, fullPage: true }); };
  await mg.goto('http://localhost:8781/installer/#manage'); await mg.waitForSelector('[data-mtruck]'); await mshot('20-manager-pick-truck');
  await mg.click('[data-mtruck="GMC 2"]'); await mg.waitForSelector('[data-mview]'); await mshot('21-manager-gmc2-team');
  await mg.click('[data-mview="u1"]'); await mg.waitForSelector('#mExit'); await mg.waitForSelector('.leave'); await mshot('22-view-only-mike-today');
  await mg.goto('http://localhost:8781/installer/#start'); await mg.waitForSelector('.trucks'); await mshot('23-view-only-mike-start');
  await mg.click('[data-truck="Ford"]'); await mg.waitForTimeout(200); await mshot('23b-view-only-tap-blocked');
  await mg.goto('http://localhost:8781/installer/#done/1'); await mg.waitForSelector('[data-dc]'); await mg.click('[data-dc]'); await mshot('24-view-only-mike-job1-ticks');
  const viewWrites = writes.length;
  await mg.click('#mExit'); await mg.waitForSelector('[data-mprac]');
  await mg.click('[data-mprac="u2"]'); await mg.waitForSelector('#mReset'); await mshot('25-practice-dan-start');
  await mg.goto('http://localhost:8781/installer/#job/1'); await mg.waitForSelector('.dt'); await mshot('26-practice-dan-job');
  await mg.goto('http://localhost:8781/installer/#start'); await mg.waitForSelector('[data-truck]'); await mg.click('[data-truck="Muffin"]'); await mg.waitForTimeout(400);
  await mg.click('[data-v="tires"][data-val="ok"]'); await mg.waitForTimeout(300); await mshot('27-practice-dan-switched-truck');
  const pd = await mg.evaluate(() => Object.keys(localStorage).filter((k) => k.includes('practice')).map((k) => localStorage.getItem(k)).join(''));
  await mg.waitForSelector('#mSkip'); await mshot('32-practice-skip-button'); await mg.click('#mSkip'); await mg.waitForSelector('.leave'); await mshot('33-practice-after-skip');
  console.log('practice skip:', (await mg.$('#mExit')) && mg.url().includes('#today') ? 'PASS' : 'FAIL');
  console.log('practice kept on the phone:', pd.includes('Muffin') && pd.includes('"tires":"ok"') ? 'PASS' : 'FAIL');
  console.log('manager view: writes sent in view', viewWrites, 'in practice', writes.length - viewWrites, 'modes', modes.join(','), viewWrites + writes.length === 0 && modes[0] === 'view' ? 'PASS' : 'FAIL');
  await mg.close();
  // NEAREST HOSPITAL (Andrew 23 Dec): phone in Kitchener, button on every screen, sheet names it first
  const er = await b.newContext({ viewport: { width: 400, height: 860 }, deviceScaleFactor: 2, hasTouch: true, geolocation: { latitude: 43.452, longitude: -80.49 }, permissions: ['geolocation'] });
  await er.addInitScript(() => { localStorage.setItem('gidc:session', JSON.stringify({ access_token: 'x', refresh_token: 'y', user: { id: 'u1', email: 'mike@example.com' } })); window.open = () => null; });
  const ep = await er.newPage(); await routes(ep); ep.on('pageerror', (e) => errs.push(e.message));
  await ep.goto('http://localhost:8781/installer/#start'); await ep.waitForSelector('[data-er]'); await ep.screenshot({ path: `${OUT}/28-hospital-button.png`, clip: { x: 0, y: 0, width: 400, height: 160 } });
  await ep.click('[data-er]'); await ep.waitForSelector('a.btn.red[href*="maps"]'); await ep.waitForTimeout(300);
  await ep.screenshot({ path: `${OUT}/29-nearest-hospital.png` });
  const ern = await ep.textContent('.sheet');
  console.log('nearest hospital:', /Grand River|St. Mary/.test(ern) && !(await ep.$('a[href^="tel:"]')) ? 'PASS' : 'FAIL', ern.slice(0, 120));
  await er.close();
  const er2 = await b.newContext({ viewport: { width: 400, height: 860 }, deviceScaleFactor: 2, geolocation: { latitude: 43.98, longitude: -80.735 }, permissions: ['geolocation'] });
  await er2.addInitScript(() => { localStorage.setItem('gidc:session', JSON.stringify({ access_token: 'x', refresh_token: 'y', user: { id: 'u1', email: 'mike@example.com' } })); });
  const ep2 = await er2.newPage(); await routes(ep2);
  await ep2.goto('http://localhost:8781/installer/#start'); await ep2.waitForSelector('[data-er]'); await ep2.click('[data-er]'); await ep2.waitForSelector('a.btn.red[href*="maps"]'); await ep2.waitForTimeout(300);
  await ep2.screenshot({ path: `${OUT}/30-hospital-call-ahead.png` });
  console.log('call ahead second choice:', /Call Ahead, May Close Overnight/.test(await ep2.textContent('.sheet')) ? 'PASS' : 'FAIL');
  await er2.close();
  // PHASE 1 JAMBS (Andrew 24 Dec): a jambs only job, its drawing, takeoff on the loading list, short sign off
  const jc = await b.newContext({ viewport: { width: 400, height: 860 }, deviceScaleFactor: 2 });
  await jc.addInitScript(() => { localStorage.setItem('gidc:session', JSON.stringify({ access_token: 'x', refresh_token: 'y', user: { id: 'u1', email: 'mike@example.com' } })); });
  const jp = await jc.newPage(); await routes(jp); jp.on('pageerror', (e) => errs.push(e.message));
  const JJ = [{ ...J[0], notes: '[Phase 1 Jambs] Two openings', phase: 'jambs' }];
  const sheet = [{ order_id: 5210, job_id: 'q1', openings: [
      { n: '1', location: 'Main Bath', jamb_w: 4.625, swing: 'LI', hinge_match: false, open_w: 32.5, open_h: 82, door_type: 'Single Swing', product: '1.375 Hollow' },
      { n: '4', location: 'Front Hall', jamb_w: 6.625, swing: null, hinge_match: true, open_w: null, open_h: null, door_type: 'Double Swing Dummy', product: '1.375 Solid' }],
    takeoff: [{ opening: '1', location: 'Main Bath', piece: 'hinge', jamb_w: 4.625, qty: 1, length_in: 84 }, { opening: '1', location: 'Main Bath', piece: 'strike', jamb_w: 4.625, qty: 1, length_in: 84 }, { opening: '1', location: 'Main Bath', piece: 'header', jamb_w: 4.625, qty: 1, length_in: 84 },
      { opening: '4', location: 'Front Hall', piece: 'hinge', jamb_w: 6.625, qty: 2 }, { opening: '4', location: 'Front Hall', piece: 'header', jamb_w: 6.625, qty: 1, length_in: 84 }, { opening: '1', piece: 'shims', qty: 1 }, { opening: '4', piece: 'shims', qty: 1 }] }];
  const jloads = [];
  await jp.route('**/rpc/installer_day', r => r.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify({ ...day('GMC 2'), jobs: JJ, jamb_sheets: sheet, loads: jloads, photos: [], signoffs: [], myday: { day: D, truck: 'GMC 2', confirmed_at: new Date().toISOString(), checklist: {} } }) }));
  await jp.route('**/rpc/install_load_scan', r => { const a = JSON.parse(r.request().postData()); const row = { id: jloads.length + 900, appt_id: a.p_appt, item: a.p_item, qty: a.p_qty, at: new Date().toISOString() }; jloads.push(row); r.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(row) }); });
  const jshot = async (n) => { await jp.waitForTimeout(450); await jp.screenshot({ path: `${OUT}/${n}.png`, fullPage: true }); };
  await jp.goto('http://localhost:8781/installer/#today'); await jp.waitForSelector('.tag.b'); await jshot('50-phase1-today');
  await jp.goto('http://localhost:8781/installer/#job/1'); await jp.waitForSelector('[data-go="#jamb/1/0"]'); await jshot('51-phase1-job');
  const pj = await jp.textContent('.wrap');
  await jp.click('[data-go="#jamb/1/0"]'); await jp.waitForSelector('.draw svg'); await jshot('52-phase1-jamb-drawing-single');
  await jp.goto('http://localhost:8781/installer/#jamb/1/1'); await jp.waitForSelector('.draw svg'); await jshot('53-phase1-jamb-drawing-double-missing');
  const pj2 = await jp.textContent('.wrap');
  await jp.goto('http://localhost:8781/installer/#load'); await jp.waitForSelector('[data-tapload]'); await jshot('54-phase1-loading-takeoff');
  const jb4 = await jp.locator('[data-tapload]').count(); await jp.click('[data-tapload]'); await jp.waitForTimeout(600);
  const jaf = await jp.locator('[data-tapload]').count();
  await jp.goto('http://localhost:8781/installer/#sign/1'); await jp.waitForSelector('#sigc'); await jshot('55-phase1-sign-off');
  const ps = await jp.textContent('.wrap');
  console.log('phase 1 jambs:', /Phase 1/.test(pj) && !/Invoice/.test(pj) && /Missing/.test(pj) && /Not on the jamb sheet/.test(pj2) && /CONFIRM EXISTING HINGE/.test(pj2) && jb4 === 6 && jaf === 5 && !/Payment|Invoice/.test(ps) ? "PASS" : "FAIL", jb4, jaf);
  await jc.close();
  // ODOMETER FROM TITAN: a fresh phone on GMC 2 gets 263325 filled in
  const oc = await b.newContext({ viewport: { width: 400, height: 860 }, deviceScaleFactor: 2 });
  await oc.addInitScript(() => { localStorage.setItem('gidc:session', JSON.stringify({ access_token: 'x', refresh_token: 'y', user: { id: 'u1', email: 'mike@example.com' } })); localStorage.setItem('gidc:installer:' + (function(){ const d = new Date(); return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0'); })(), JSON.stringify({ truck: 'GMC 2' })); });
  const op = await oc.newPage(); await routes(op); op.on('pageerror', (e) => errs.push(e.message));
  await op.route('**/rpc/installer_day', r => r.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify({ ...day('GMC 2'), myday: null, toolbox_week: { day: (function(){ const d = new Date(); d.setDate(d.getDate() - ((d.getDay() + 6) % 7)); return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0'); })(), at: new Date(Date.now() - 2 * 86400000).toISOString(), crew: ['Mike Sample', 'Dan Sample'] } }) }));
  await op.goto('http://localhost:8781/installer/#start'); await op.waitForSelector('#odo'); await op.waitForTimeout(900);
  const ov = await op.inputValue('#odo'); const el = await op.$('#odo'); await el.scrollIntoViewIfNeeded();
  await op.evaluate(() => { document.querySelector('.foot').style.display = 'none'; }); const bb = await el.boundingBox(); await op.screenshot({ path: `${OUT}/31-odometer-from-titan.png`, fullPage: true, clip: { x: 0, y: Math.max(0, bb.y + (await op.evaluate(() => scrollY)) - 120), width: 400, height: 260 } });
  console.log('odometer from titan:', ov === '263325' ? 'PASS' : 'FAIL ' + ov);
  await op.evaluate(() => { const e = [...document.querySelectorAll('.sec')].find((x) => /Toolbox/.test(x.textContent)); e.scrollIntoView(); });
  await op.screenshot({ path: `${OUT}/35-safety-meeting-weekly.png` });
  console.log('weekly meeting:', /Done This Week/.test(await op.textContent('#app')) && !(await op.$('[data-tb]')) ? 'PASS' : 'FAIL');
  await oc.close();
  // PICK AN INSTALLER on a computer (Andrew 23 Dec): one click in, Skip in the bar, switch, exit
  const pc = await b.newContext({ viewport: { width: 1280, height: 800 }, deviceScaleFactor: 1 });
  await pc.addInitScript(() => { localStorage.setItem('gidc:session', JSON.stringify({ access_token: 'x', refresh_token: 'y', user: { id: 'u1', email: 'mike@example.com' } })); window.open = () => null; });
  const pp = await pc.newPage(); await routes(pp); pp.on('pageerror', (e) => errs.push(e.message));
  const pw = [];
  await pp.route('https://baakegbtuygtldksmant.supabase.co/**', async (route) => {
    const u = route.request().url(); let body = {}; try { body = route.request().postDataJSON() || {}; } catch {}
    const j = (x) => route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(x) });
    if (u.includes('/rpc/install_installers')) return j([{ id: 'u2', name: 'Dan Sample', jobs: 0, next_day: ymd(new Date(Date.now() + 5 * 86400000)) }, { id: 'u1', name: 'Mike Sample', jobs: 3, trucks: 'GMC 2' }]);
    if (u.includes('/rpc/install_person_view')) return j({ ...day('GMC 2'), me: body.p_uid === 'u2' ? 'Dan Sample' : 'Mike Sample', myday: null, jobs: body.p_uid === 'u2' ? [J[1]] : J, loads: [], events: [], photos: [], signoffs: [], progress: {} });
    if (u.includes('/rpc/install_mode_set')) return j(body.p_mode);
    if (u.includes('/rpc/installer_day')) return j({ ...day('GMC 2'), manager: true, myday: null, jobs: [] });
    if (/rpc\/(installer_set_day|install_load_scan|install_load_undo|install_event|install_progress_save)/.test(u) || (u.includes('/functions/v1/installer') && !['eta', 'closet', 'positions'].includes(body.action))) { pw.push(u); return j({}); }
    return route.fallback();
  });
  const pshot = async (n) => { await pp.waitForTimeout(450); await pp.screenshot({ path: `${OUT}/${n}.png` }); };
  await pp.goto('http://localhost:8781/installer/'); await pp.waitForSelector('a[href="#people"]'); await pshot('40-pc-entry-bar');
  await pp.click('a[href="#people"]'); await pp.waitForSelector('[data-mperson]'); await pshot('41-pc-pick-installer');
  await pp.click('[data-mperson="u1"]'); await pp.waitForSelector('#mSkip'); await pshot('42-pc-mike-start');
  await pp.click('#mSkip'); await pp.waitForSelector('.leave'); await pshot('43-pc-mike-today-after-skip');
  await pp.click('.job'); await pp.waitForTimeout(400); await pshot('44-pc-mike-job');
  await pp.click('button[data-go="#people"]'); await pp.waitForSelector('[data-mperson="u2"]'); await pp.click('[data-mperson="u2"]'); await pp.waitForSelector('#mExit'); await pp.waitForTimeout(500); await pshot('45-pc-switched-to-dan');
  const dan = await pp.textContent('#app');
  await pp.click('#mExit'); await pp.waitForSelector('[data-mperson]');
  console.log('pick an installer:', pw.length === 0 && /Dan Sample/.test(dan) ? 'PASS' : 'FAIL writes ' + pw.length);
  await pc.close();
  const no = await ctx.newPage(); await routes(no);
  await no.route('**/rpc/installer_day', r => r.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify({ ...day('GMC 2'), manager: false }) }));
  await no.goto('http://localhost:8781/installer/'); await no.waitForTimeout(700);
  console.log('crews see not open yet:', /Not Open Yet/.test(await no.textContent('#app')) ? 'PASS' : 'FAIL'); await no.close();
  console.log('errors:', errs.length ? errs : 'none');
  // office view and customer page on a laptop and phone
  const o = await ctx.newPage(); await routes(o); await o.setViewportSize({ width: 1280, height: 800 });
  await o.goto('http://localhost:8781/installs/'); await o.waitForSelector('.alert'); await o.waitForTimeout(800); await o.screenshot({ path: `${OUT}/13-office-installs-today.png` });
  const t = await ctx.newPage(); await routes(t);
  await t.goto('http://localhost:8782/track.html?t=' + 'a'.repeat(36)); await t.waitForSelector('.eta'); await t.waitForTimeout(600); await t.screenshot({ path: `${OUT}/14-customer-tracking.png` });
  await b.close(); process.exit(errs.length ? 1 : 0);
})();
