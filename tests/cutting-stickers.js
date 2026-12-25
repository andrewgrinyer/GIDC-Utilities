// Cutting screen: production stickers, trim pieces and the build sheet
// (Andrew 21 Dec 2026). The real page in Chromium, every Supabase answer
// made up here. Never touches Supabase.
//   node tests/cutting-stickers.js            checks
//   SHOTS=dir node tests/cutting-stickers.js  also saves pictures
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..', 'tools-site');
const PAGE = process.argv[2] || path.join(ROOT, 'cutting', 'index.html');
const SHOTS = process.env.SHOTS;
const day = (() => { const d = new Date(); return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0'); })();
const order = { access_order_id: 4955, order_no: '4953', client: 'HULL, 1534', cut_date: day, order_status: 'In Production', folder_found: true,
  info: { sold: '2026-12-02', phone: '905 555 0142', address: '1534 Main St., Guelph, ON' },
  lines: [
    { id: 8598, opening: '6', location: 'Bed 2 Clst', type_id: 4, type: 'ByPass', qty: 2, core: 'HC', thick: '1 3/8"', colour: 'Extra White',
      open_w: 48, open_h: 87.5, order_w: 24, order_h: 86.625, cut_w: 24, cut_h: 86.625, valance: 48.5, bump_stops: true, bump_l: 85.875, bump_r: 85.875, floor_strip: true,
      handle_type_id: 6, handle_type: 'Finger Pull Round', status: 'Received', sheet: { product: 'Interior Doors', DoorRollerSetNumber: '1', DoorFloorGuideNumber: '0', DoorTrackLength: '48', DoorTrackNumber: '1' },
      panels: [{ id: 15371, number: 8, position: 'A', style: 'Mercer' }, { id: 15372, number: 9, position: 'B', style: 'Mercer' }] },
    { id: 8590, opening: '2', location: 'bd', type_id: 7, type: 'Double Swing Dummy', qty: 2, core: 'HC', thick: '1 3/8"', colour: 'Extra White',
      open_w: 60, open_h: 80, order_w: 30, order_h: 80, router: true, mag_catch: true, status: 'Received', note: '',
      sheet: { product: 'Interior Doors', DoorRollerSetNumber: '0', handle: '', DoorAddPine: false },
      panels: [{ id: 15360, number: 1, position: 'A', active: true, style: 'Flat Slab', model: 'Lynden' }, { id: 15361, number: 2, position: 'B', style: 'Flat Slab', model: 'Lynden' }] }
  ] };
// a big order: 7 bypass openings with everything filled in, for the 5 per page check
const big = JSON.parse(JSON.stringify(order)); big.access_order_id = 4960; big.order_no = '4960'; big.client = 'LONGNAME, 99';
big.lines = Array.from({ length: 7 }, (_, i) => Object.assign(JSON.parse(JSON.stringify(order.lines[0])), { id: 9000 + i, opening: String(i + 1),
  note: i === 2 ? 'Customer signed off on over width.' : '', router: true, bore: true, mag_catch: true, restile: true,
  sheet: { product: 'Interior Doors', DoorRollerSetNumber: '2', DoorFloorGuideNumber: '1', DoorFingerPullNumber: '2', DoorHingeQuantity: '3', handle: 'Collins', handle_finish: 'Black', frame: 'Pecan', trim_style: 'Colonial' },
  panels: [{ id: 20000 + i * 3, number: i * 3 + 1, position: 'A', style: 'Mercer' }, { id: 20001 + i * 3, number: i * 3 + 2, position: 'B', style: 'Mercer' }, { id: 20002 + i * 3, number: i * 3 + 3, position: 'C', style: 'Mercer' }] }));
// retail names: Last, First, house number from the address (Andrew 21 Dec)
const retail = [['Kendall, John', '15 Maitland Pl', 'Kendall, John, 15'], ['Smith, Ann', '5-120 King St W', 'Smith, Ann, 120'], ['Lee, Bo', '12A Elm St', 'Lee, Bo, 12A'], ['Roe, Al', 'RR 2', 'Roe, Al']]
  .map((r, i) => ({ access_order_id: 5000 + i, order_no: String(6000 + i), client: r[0], cut_date: day, folder_found: true, info: { street: r[1] }, lines: [], want: r[2] }));
// one old letterless trim scan already on line 8598: it fills the valance
const scans = [{ id: 1, kind: 'trim', how: 'scan', access_order_id: 4955, door_order_id: 8598, panel_id: null, state: 'nothing', part: null, scanned_at: new Date().toISOString() }];
let failed = 0; const check = (ok, m) => { console.log((ok ? 'ok    ' : 'FAIL  ') + m); if (!ok) failed++; };

(async () => {
  const calls = [], prints = [{ access_order_id: 4955, code: '15371', printed_at: new Date().toISOString() }];
  const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 1600, height: 1000 } });
  pg.on('pageerror', e => { console.log('page error: ' + e.message); failed++; });
  await pg.route('**/*', async r => {
    const u = new URL(r.request().url()), J = x => r.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(x) });
    if (u.hostname === 'tools.test') {
      if (u.pathname === '/gate.js') return r.fulfill({ contentType: 'text/javascript', body:
        "window.GIDCAuth={load:function(){},signOut:function(){},needed:function(){return false},gate:function(o){},whoami:function(){return Promise.resolve({role:'manufacturing'})},api:function(p,o){return fetch('https://sb.test'+p,o||{})},user:function(){return {id:'x'}},role:function(){return 'manufacturing'},headers:function(){return {}},ready:function(f){f&&f();return Promise.resolve()}};" });
      const f = u.pathname === '/cutting/' ? PAGE : path.join(ROOT, u.pathname);
      return fs.existsSync(f) && fs.statSync(f).isFile() ? r.fulfill({ path: f }) : r.fulfill({ status: 404, body: '' });
    }
    if (u.pathname.includes('/rpc/')) { const fn = u.pathname.split('/').pop(); calls.push([fn, JSON.parse(r.request().postData() || '{}')]);
      if (fn === 'cut_scan') return J({ ok: true, message: 'marked cut', order_id: 4955, line: 8598, part: 'R' });
      if (fn === 'cut_stickers_printed') { const a = JSON.parse(r.request().postData()); a.p_codes.forEach(c => prints.push({ access_order_id: a.p_order, code: c, printed_at: new Date().toISOString() })); return J({ ok: true, printed: 1 }); }
      return J(null); }
    if (u.pathname.endsWith('/cut_state')) return J([{ revision: 1, last_seen: new Date().toISOString() }]);
    if (u.pathname.endsWith('/cut_orders')) return J([order, big].concat(retail));
    if (u.pathname.endsWith('/cut_scans')) { check(u.search.includes('part'), 'scans are read with their piece'); return J(scans); }
    if (u.pathname.endsWith('/cut_sticker_prints')) return J(prints);
    return J([]);
  });
  await pg.addInitScript(() => { window.__fs = 0; Element.prototype.requestFullscreen = function () { window.__fs++; return Promise.resolve(); }; });
  await pg.addInitScript(() => localStorage.setItem('gidc:cutting', JSON.stringify({ open: { L: 4955, R: null } })));
  await pg.goto('https://tools.test/cutting/');
  await pg.locator('#paneL [data-stk]').waitFor({ timeout: 15000 });
  await pg.evaluate(() => { window.__docs = []; GIDC_STICKERS.printDoc = function (t, css, body, done) { window.__docs.push({ t: t, css: css, body: body }); if (done) setTimeout(done, 0); }; });
  const names = await pg.$$eval('#orders .o .n', els => els.map(e => e.textContent));
  retail.forEach(r => check(names.includes(r.order_no + ' ' + r.want), 'screen name ' + r.want));
  check(names.includes('4953 HULL, 1534'), 'dealer job shows the number once: 4953 HULL, 1534');
  await pg.click('#paneL [data-all]').catch(() => {});
  const items = await pg.$$eval('#paneL td.it b', els => els.map(e => e.textContent));
  check(['Door 6 Valance', 'Door 6 Bump Stop Left', 'Door 6 Bump Stop Right', 'Door 6 Floor Strip'].every(x => items.includes(x)), 'each trim piece is its own item: ' + items.filter(x => /Valance|Bump|Floor/.test(x)).join(', '));
  const done = await pg.$$eval('#paneL tr.done td.it b', els => els.map(e => e.textContent));
  check(done.includes('Door 6 Valance') && !done.includes('Door 6 Bump Stop Left'), 'an old letterless scan fills the valance only');
  check(await pg.locator('#paneL tr span.stk').count() === 1, 'a printed sticker shows STK');
  if (SHOTS) await pg.screenshot({ path: path.join(SHOTS, '2-cutting-screen.png') });
  for (const w of [1280, 1920, 2560]) {
    await pg.setViewportSize({ width: w, height: Math.round(w * 9 / 16) }); await pg.waitForTimeout(300);
    const bw = await pg.locator('#drawL .borebtn').evaluate(e => e.getBoundingClientRect().width).catch(() => 0);
    check(bw > 0 && bw <= 102, 'Remove Handle Bore stays small at ' + w + ' wide: ' + Math.round(bw) + ' px');
    const clip = await pg.locator('#drawL .actrow button').evaluateAll(bs => bs.some(b => b.scrollWidth > b.clientWidth + 1 || b.getBoundingClientRect().right > b.closest('.info').getBoundingClientRect().right + 1));
    check(!clip, 'no button text clipped at ' + w);
    for (const iw of [null, 180]) {
      if (iw) await pg.locator('#drawL .info').evaluate((e, v) => { e.style.flex = '0 0 ' + v + 'px'; e.style.maxWidth = v + 'px'; }, iw);
      const r = await pg.locator('#drawL .actrow button').evaluateAll(bs => { const a = bs.map(b => b.getBoundingClientRect()); const box = bs[0].closest('.info').getBoundingClientRect();
        return { side: a.length === 2 && Math.abs(a[0].top - a[1].top) < 2 && a[1].left >= a[0].right, clip: bs.some(b => b.scrollWidth > b.clientWidth + 1) || a.some(x => x.right > box.right + 1) }; });
      if (SHOTS && iw && w === 1920) await pg.locator('#drawL .actrow').screenshot({ path: path.join(SHOTS, 'row-180.png') });
      check(r.side && !r.clip, 'buttons side by side, nothing clipped at ' + w + (iw ? ' in a ' + iw + ' px column' : ''));
      if (iw) await pg.locator('#drawL .info').evaluate(e => { e.style.flex = ''; e.style.maxWidth = ''; });
    }
    if (SHOTS) await pg.locator('#drawL .info').screenshot({ path: path.join(SHOTS, 'info-' + w + '.png') });
  }
  await pg.setViewportSize({ width: 1600, height: 1000 });
  check(await pg.evaluate(() => window.__fs) > 0, 'a tap asks the browser for full screen');

  await pg.click('#paneL [data-stk]');
  const st = await pg.evaluate(() => window.__docs.pop());
  const codes = [...st.body.matchAll(/<div class="stk (door|trim)">/g)].length;
  check(codes === 8, 'Print Stickers makes 8 labels (4 doors, 4 trim): ' + codes);
  check(/size:3\.5in 1\.1in/.test(st.css), 'labels are 3.5 x 1.1 inch');
  check(st.body.includes('>2 A<small>RTR</small>') && st.body.includes('>2 P<small>RTR</small>'), 'double swing marked A and P, RTR when cut on router');
  check(st.body.includes('>6 B<') && st.body.includes('Door: 2 of 4') && st.body.includes('HULL 1534'), 'bypass door 6 B, door count, name and house number');
  const pr = calls.filter(c => c[0] === 'cut_stickers_printed').pop();
  check(pr && pr[1].p_codes.join(',') === '15360,15361,15371,15372,8598V,8598L,8598R,8598F', 'the print is recorded with every code: ' + (pr && pr[1].p_codes.join(',')));

  // bifold tracks (Andrew 23 Dec): 1 for a single, 2 for a double, premium the same, none for GDL
  const trk = await pg.evaluate(() => {
    const L = (id, op, t, q, gdl) => ({ id: id, opening: op, type_id: t, type: 'BiFold', qty: q, gdl: !!gdl, open_w: 30 * q, order_w: 30, order_h: 80, colour: 'Extra White',
      panels: gdl ? [] : Array.from({ length: 2 * q }, (_, i) => ({ id: id * 10 + i, position: 'ABCD'[i], style: 'Mercer' })) });
    const o = { access_order_id: 1, order_no: '1', client: 'KENDALL, 15', info: {}, lines: [L(8601, '2', 3, 1), L(8644, '7', 3, 2), L(8650, '9', 11, 2), L(8660, '4', 3, 1, true)] };
    const t = GIDC_CUT.stickersOf(o).filter(s => s.kind === 'track');
    return { codes: t.map(s => s.code + '=' + s.big + '/' + s.size).join(','), html: GIDC_STICKERS.sticker(t[1]) };
  });
  check(trk.codes === '8601T1=2AB/30,8644T1=7AB/60,8644T2=7CD/60,8650T1=9AB/60,8650T2=9CD/60', 'track stickers: single 2AB, double 7AB 7CD, premium the same, none for GDL: ' + trk.codes);
  check(/Bifold Track/.test(trk.html) && />7CD</.test(trk.html.replace('>7AB<', '')) || />7AB</.test(trk.html), 'a track sticker reads Bifold Track with the big door mark');
  check(!(await pg.locator('#paneL [data-bs]').getAttribute('class')).includes('done'), 'Build Sheet is green before it is printed');
  await pg.waitForFunction(() => document.querySelector('#paneL [data-stk]').classList.contains('done'), null, { timeout: 8000 }).catch(() => {});
  check((await pg.locator('#paneL [data-stk]').getAttribute('class')).includes('done'), 'Print Stickers goes grey once printed');
  let asked = '';
  pg.once('dialog', d => { asked = d.message(); d.dismiss(); });
  await pg.click('#paneL [data-stk]'); await pg.waitForTimeout(300);
  check(/already been printed/.test(asked) && !(await pg.evaluate(() => window.__docs.length)), 'a second press asks first, and Cancel prints nothing');
  // one sticker: select bump stop right, Print This Sticker
  await pg.click('#paneL tr[data-key="t8598R"] td.it');
  await pg.click('#drawL [data-stk1]');
  const one = await pg.evaluate(() => window.__docs.pop());
  check(one && [...one.body.matchAll(/class="stk /g)].length === 1 && one.body.includes('Bump Stop Right'), 'Print This Sticker prints only that piece');

  // a hand tick of a trim piece names the piece
  pg.once('dialog', d => d.accept());
  await pg.click('#paneL tr[data-key="t8598R"] [data-tick]');
  await pg.waitForTimeout(400);
  const tk = calls.filter(c => c[0] === 'cut_scan').pop();
  check(tk && tk[1].p_part === 'R' && tk[1].p_line === 8598, 'a hand tick sends the piece');

  // a scanned trim sticker with a letter goes up as typed
  await pg.keyboard.type('8598L'); await pg.keyboard.press('Enter'); await pg.waitForTimeout(400);
  const sc = calls.filter(c => c[0] === 'cut_scan').pop();
  check(sc && sc[1].p_code === '8598L', 'scanner letters reach the scan: ' + (sc && sc[1].p_code));

  await pg.click('#paneL [data-bs]');
  const bs = await pg.evaluate(() => window.__docs.pop());
  await pg.waitForFunction(() => document.querySelector('#paneL [data-bs]').classList.contains('done'), null, { timeout: 8000 }).catch(() => {});
  check((await pg.locator('#paneL [data-bs]').getAttribute('class')).includes('done'), 'Build Sheet goes grey once printed');
  if (SHOTS) await pg.screenshot({ path: path.join(SHOTS, '7-grey-buttons.png') });
  check(bs && bs.body.includes('Opening 6') && bs.body.includes('Opening 2'), 'build sheet has both openings');
  check(!/Roller Sets<\/th><td>0|Floor Guides|Frame Colour|Barn Door Track|Add Pine/.test(bs.body), 'fields that do not apply are left off');
  check(bs.body.includes('Cut on Router') && bs.body.includes('Mag Catch') && bs.body.includes('Add Floor Strip'), 'ticked fields show');
  await pg.click('[data-open="R"][data-id="4960"]');
  await pg.click('#paneR [data-bs]');
  const bb = await pg.evaluate(() => window.__docs.pop());
  check(/size:8\.5in 11in/.test(bb.css) && bb.body.includes('grinyer-logo.png'), 'letter size, logo at the top');
  const p4 = await b.newPage({ viewport: { width: 816, height: 1056 } });
  const logo = 'data:image/png;base64,' + fs.readFileSync(path.join(ROOT, 'cutting', 'grinyer-logo.png')).toString('base64');
  await p4.setContent('<html><head><style>' + bb.css + '</style></head><body>' + bb.body.replace(/https:\/\/tools\.test\/cutting\/grinyer-logo\.png/g, logo) + '</body></html>');
  await p4.waitForTimeout(300);
  await p4.pdf({ path: '/tmp/bs-big.pdf', width: '8.5in', height: '11in', preferCSSPageSize: true });
  const firstPage = await p4.evaluate(() => { const usable = (11 - 0.7) * 96; return [...document.querySelectorAll('.op')].filter(e => e.getBoundingClientRect().bottom <= usable).length; });
  check(firstPage >= 5, 'at least 5 openings on the first page: ' + firstPage);
  if (SHOTS) {
    fs.copyFileSync('/tmp/bs-big.pdf', path.join(SHOTS, '5-build-sheet-7-openings.pdf'));
    await p4.setViewportSize({ width: 816, height: 1056 }); await p4.screenshot({ path: path.join(SHOTS, '5-build-sheet-page-1.png') });
    const p2 = await b.newPage({ viewport: { width: 900, height: 600 }, deviceScaleFactor: 2 });
    await p2.setContent('<html><head><style>body{background:#888;padding:20px;margin:0}' + st.css.replace(/@page\{[^}]*\}/, '') + '.stk{margin:0 0 14px;box-shadow:0 1px 4px #0006}</style></head><body>' + st.body + '</body></html>');
    await p2.screenshot({ path: path.join(SHOTS, '3-stickers-printed.png'), fullPage: true });
    const els = await p2.$$('.stk');
    for (let i = 0; i < els.length; i++) await els[i].screenshot({ path: path.join(SHOTS, 'label-' + i + '.png') });
    const p3 = await b.newPage({ viewport: { width: 816, height: 1056 }, deviceScaleFactor: 2 });
    await p3.setContent('<html><head><style>' + bs.css + 'body{padding:.45in;background:#fff}</style></head><body>' + bs.body + '</body></html>');
    await p3.screenshot({ path: path.join(SHOTS, '4-build-sheet.png'), fullPage: true });
    await p3.pdf({ path: path.join(SHOTS, '4-build-sheet.pdf'), format: 'Letter' });
  }
  // a whole production day (Andrew 23 Dec): one print job per order, build sheets in one document
  await pg.evaluate(() => { window.__docs = []; });
  await pg.click('#daystk'); await pg.waitForTimeout(500);
  let jobs = await pg.evaluate(() => window.__docs.map(d => d.t + ':' + (d.body.match(/class="stk /g) || []).length));
  check(jobs.length === 1 && /^Stickers 4960/.test(jobs[0]), 'Day Stickers prints only the order not printed yet, as its own job: ' + jobs.join(', '));
  await pg.waitForFunction(() => document.getElementById('daystk').classList.contains('done'), null, { timeout: 8000 }).catch(() => {});
  check((await pg.locator('#daystk').getAttribute('class')).includes('done'), 'Day Stickers goes grey once the whole day is printed');
  await pg.evaluate(() => { window.__docs = []; });
  let dq = ''; pg.once('dialog', d => { dq = d.message(); d.accept(); });
  await pg.click('#daystk'); await pg.waitForTimeout(600);
  jobs = await pg.evaluate(() => window.__docs.map(d => d.t));
  check(/already been printed/.test(dq) && jobs.length === 2 && /^Stickers 4953/.test(jobs[0]) && /^Stickers 4960/.test(jobs[1]), 'a second press asks, then prints every order, one job each, in schedule order: ' + jobs.join(', '));
  await pg.evaluate(() => { window.__docs = []; });
  pg.once('dialog', d => d.accept());
  await pg.click('#daybs'); await pg.waitForTimeout(500);
  const dbs = await pg.evaluate(() => window.__docs.map(d => ({ t: d.t, pages: (d.body.match(/class="pg"/g) || []).length, css: d.css })));
  check(dbs.length === 1 && dbs[0].pages === 2 && /break-after:page/.test(dbs[0].css), 'Day Build Sheets: one document, each order on its own pages: ' + JSON.stringify(dbs.map(d => d.t + ' ' + d.pages)));
  if (SHOTS) await pg.locator('.day').screenshot({ path: path.join(SHOTS, 'day-buttons.png') });
  await b.close(); process.exit(failed ? 1 : 0);
})();
