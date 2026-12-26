// Finishing screen (Tools 3.27) end to end: the real page, driven in Chromium
// at iPad size, talking to the REAL sql/finishing.sql on the throwaway local
// Postgres (socket /tmp/pg, port 5499; run sql/tests/finishing.sh first so
// the database "t" has cutting.sql + finishing.sql). Never touches Supabase.
//   node tests/finishing-screen.js [shots folder]
const { chromium } = require('playwright');
const { execFileSync } = require('child_process');
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..', 'tools-site');
const SHOTS = process.argv[2] || null;
const SHOP = "md5('manufacturing')::uuid";

function sql(q, asShop) {
  const pre = asShop ? `set role authenticated; select set_config('request.jwt.claim.sub', ${SHOP}::text, false) \\g /dev/null\n` : '';
  return execFileSync('psql', ['-h', '/tmp/pg', '-p', '5499', '-U', 'postgres', '-X', '-q', '-tA', 't'], { input: pre + q + ';\n' }).toString().trim();
}
const lit = s => "'" + String(s).replace(/'/g, "''") + "'";

// ---- fixture: three orders as the cutting server would load them
const today = new Date(), d = n => { const x = new Date(today); x.setDate(x.getDate() + n); return x.toISOString().slice(0, 10); };
let pid = 20000, lid = 9000;
function line(opening, type_id, type, w, h, qty, style, colour, status, extra) {
  const n = type_id === 3 ? qty * 2 : qty, ps = [];
  for (let i = 0; i < n; i++) ps.push({ id: ++pid, number: Number(opening), position: String.fromCharCode(65 + i), active: type_id === 2 ? i === 1 : false, style });
  return Object.assign({ id: ++lid, opening, type_id, type, qty, order_w: w, order_h: h, open_w: extra && extra.open_w, open_h: extra && extra.open_h, colour, status: status || 'Order Pending', panels: ps }, extra || {});
}
const orders = [
  { order_id: 7101, order_no: '12045', client: 'Smith, Jane', cut_date: d(-1), lines: [
    line('1', 1, 'Single Swing', 30, 80, 1, '2 Panel Shaker', 'Simply White OC-117'),
    line('2', 1, 'Single Swing', 36, 80, 1, '2 Panel Shaker', 'Simply White OC-117'),
    line('3', 2, 'Double Swing', 24, 80, 2, '2 Panel Shaker', 'Simply White OC-117'),
    line('4', 3, 'BiFold', 30, 80, 2, '2 Panel Shaker', 'Simply White OC-117', null, { open_w: 60, open_h: 80.5 }),
    line('5', 4, 'ByPass', 36, 80, 2, '2 Panel Shaker', 'Simply White OC-117', null, { cut_w: 36, cut_h: 80 })] },
  { order_id: 7102, order_no: 'SFD 1123', client: 'Benech', cut_date: d(0), lines: [
    line('1', 1, 'Single Swing', 32, 80, 1, 'Flat Slab', 'Chantilly Lace OC-65'),
    line('2', 1, 'Single Swing', 28, 80, 1, 'Flat Slab', 'Chantilly Lace OC-65')] },
  { order_id: 7103, order_no: '12028', client: 'Wong, Lee', cut_date: d(-3), lines: [
    line('1', 1, 'Single Swing', 30, 80, 1, '5 Panel Shaker', 'Hale Navy HC-154'),
    line('2', 6, 'Pocket', 28, 80, 1, '5 Panel Shaker', 'Hale Navy HC-154')] },
  { order_id: 7104, order_no: '11800', client: 'Old, Order', cut_date: d(-40), lines: [
    line('1', 1, 'Single Swing', 30, 80, 1, 'Flat Slab', 'White')] }
];
sql(`set role service_role; select cut_load(${lit(JSON.stringify(orders))}::jsonb, ${lit(d(-84))}, ${lit(d(28))}) \\g /dev/null`);
sql(`update cut_state set last_seen = now() where id = 1`);
sql(`create table if not exists production_board_lines (access_order_id int, step text, day date)`);
sql(`delete from production_board_lines; insert into production_board_lines values (7101,'prime',${lit(d(0))}),(7101,'paint',${lit(d(0))}),(7102,'prime',${lit(d(0))}),(7103,'paint',${lit(d(0))}),(7104,'prime',${lit(d(2))})`);
sql(`grant select on production_board_lines to authenticated`);
const P = o => orders.find(x => x.order_id === o).lines.flatMap(l => l.panels.map(p => p.id));

// ---- the stand in for Supabase: REST reads and RPCs go to Postgres as the shop user
function rest(url, body) {
  const u = new URL(url), p = u.pathname;
  if (p.startsWith('/rest/v1/rpc/')) {
    const fn = p.slice(13), a = JSON.parse(body || '{}');
    const args = Object.keys(a).map(k => `${k} => ${a[k] === null ? 'null' : typeof a[k] === 'number' ? a[k] : lit(a[k])}`).join(', ');
    return sql(`select ${fn}(${args})`, true);
  }
  const table = p.slice(9), cols = u.searchParams.get('select') || '*';
  let where = [];
  for (const [k, v] of u.searchParams) {
    if (k === 'select' || k === 'order') continue;
    const m = v.match(/^(eq|gte|in)\.(.*)$/); if (!m) continue;
    if (m[1] === 'eq') where.push(`${k} = ${lit(m[2])}`);
    if (m[1] === 'gte') where.push(`${k} >= ${lit(m[2])}`);
    if (m[1] === 'in') where.push(`${k} in (${m[2].slice(1, -1).split(',').map(lit).join(',')})`);
  }
  const ord = table === 'finish_marks' ? ' order by made_at desc, id desc' : '';
  return sql(`select coalesce(json_agg(x), '[]') from (select ${cols} from ${table}${where.length ? ' where ' + where.join(' and ') : ''}${ord}) x`, true);
}

(async () => {
  const fails = [];
  const ok = (c, m) => { console.log((c ? 'ok   ' : 'FAIL ') + m); if (!c) fails.push(m); };
  const b = await chromium.launch();
  const page = await b.newPage({ viewport: { width: 1180, height: 820 }, deviceScaleFactor: SHOTS ? 2 : 1, hasTouch: true });
  page.on('pageerror', e => fails.push('page error: ' + e.message));
  await page.route('**/*', async r => {
    const u = new URL(r.request().url());
    if (u.hostname === 'api.test') {
      // a table this database lacks answers 404, as Supabase would (the page then falls back)
      let body; try { body = rest(u.href, r.request().postData()); } catch (e) { return r.fulfill({ status: 404, contentType: 'application/json', body: '{"message":"not found"}' }); }
      return r.fulfill({ status: 200, contentType: 'application/json', body });
    }
    if (u.pathname === '/gate.js') return r.fulfill({ contentType: 'text/javascript', body:
      "window.GIDCAuth={load:function(){},whoami:function(){return Promise.resolve({role:'manufacturing'});},api:function(p,o){o=o||{};return fetch('https://api.test'+p,{method:o.method||'GET',body:o.body});}};" });
    if (u.pathname === '/guard.js') return r.fulfill({ contentType: 'text/javascript', body: '' });
    const f = path.join(ROOT, u.pathname.endsWith('/') ? u.pathname + 'index.html' : u.pathname);
    if (fs.existsSync(f)) return r.fulfill({ path: f });
    return r.fulfill({ status: 404, body: '' });
  });
  const shot = async n => { if (SHOTS) await page.screenshot({ path: path.join(SHOTS, n) }); };
  const scan = async code => { await page.keyboard.type(String(code)); await page.keyboard.press('Enter'); await page.waitForTimeout(700); };
  const toast = () => page.textContent('#toast');

  // the Cutting screen has scanned Smith and Wong, not Benech (Andrew: only orders marked cut)
  for (const id of P(7101).concat(P(7103))) sql(`select cut_scan(${lit(id)})`, true);
  await page.goto('https://tools.test/finishing/');
  await page.waitForSelector('.o');
  const names = await page.$$eval('.sched .o .n', e => e.map(x => x.textContent));
  ok(names.length === 2 && /12028/.test(names[0]) && /12045/.test(names[1]), 'Initial Sand lists only the 2 orders marked cut (' + names.join(' | ') + ')');
  ok(!(await page.$('#find')), 'no search box (Andrew: not needed)');
  const focused = () => page.evaluate(() => document.activeElement && document.activeElement.id);
  ok((await focused()) === 'scanbox', 'cursor is in Ready to scan on load');
  await page.click('h1, header, body', { position: { x: 5, y: 5 } }).catch(() => {});
  ok((await focused()) === 'scanbox', 'cursor back in Ready to scan after a tap elsewhere');
  // Tools 3.63: nothing a touch lands on may open the iPad keyboard
  const editable = () => page.evaluate(() => { const a = document.activeElement; return !!a && (a.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(a.tagName)); });
  ok((await page.$$('input, textarea, [contenteditable]')).length === 0, 'no text box on the page, so no keyboard');
  for (const t of ['sand', 'prime', 'final', 'paint', 'qc', 'sand']) { await page.tap(`[data-tab="${t}"]`); await page.waitForTimeout(100); if (await editable()) ok(false, 'a touch on ' + t + ' put the cursor in a text box'); }
  await page.tap('#scanbox');
  ok(!(await editable()), 'touching the tabs and the scan box never puts the cursor in a text box');
  ok((await page.textContent('#n-sand')) === '12', 'Initial Sand tab counts 12 doors');

  // initial sand: scan, tap, already, junk, not cut
  await page.click('[data-open="7101"]');
  const s = P(7101);
  for (const id of s.slice(0, 8)) await scan(id);
  ok(/initial sanded/.test(await toast()), 'scan marks a door initial sanded: ' + await toast());
  await scan(s[0]);
  ok(/already initial sanded/.test(await toast()), 'second scan says already');
  // Andrew's scanner ends a scan with Tab, not Enter
  await page.keyboard.type(String(s[7])); await page.keyboard.press('Tab'); await page.waitForTimeout(700);
  ok(/initial sanded/.test(await toast()) && /4D|already/.test(await toast()), 'a scan ending in Tab works: ' + await toast());
  ok(await page.evaluate(() => document.activeElement.id) === 'scanbox', 'after a Tab scan the scan box still has the keys');
  ok((await page.textContent('#scanbox')) === '', 'the scan box is empty after a scan');
  // a scanner that sends no end key at all: the burst stopping ends the scan
  await page.click(`[data-door="${s[0]}"]`); await page.waitForTimeout(700);   // take 1A back
  await page.keyboard.type(String(s[0])); await page.waitForTimeout(700);
  ok(/initial sanded/.test(await toast()) && !/already/.test(await toast()) && (await page.textContent('#scanbox')) === '', 'a scan with no Enter or Tab still goes through and clears: ' + await toast());
  // two scans back to back never run together
  await page.keyboard.type(String(s[1])); await page.keyboard.press('Tab'); await page.keyboard.type(String(s[2])); await page.keyboard.press('Tab'); await page.waitForTimeout(900);
  ok(/already/.test(await toast()) && /3A|Door 3/.test(await toast()), 'two scans in a row stay apart: ' + await toast());
  // keys passed on slowly (an iPad) with no end key still make a scan
  await page.click(`[data-door="${s[3]}"]`); await page.waitForTimeout(700);
  await page.keyboard.type(String(s[3]), { delay: 90 }); await page.waitForTimeout(1000);
  ok(/initial sanded/.test(await toast()) && !/already/.test(await toast()) && (await page.textContent('#scanbox')) === '', 'slow keys, no end key: still a scan after a short pause: ' + await toast());
  // typing slowly by hand is not taken as a scan until Enter
  await page.keyboard.type('12', { delay: 250 }); await page.waitForTimeout(400);
  ok((await page.textContent('#scanbox')) === '12', 'slow typing waits in the box');
  await page.keyboard.press('Enter'); await page.waitForTimeout(600);
  await scan('abc');
  ok(/not a sticker/.test(await toast()), 'junk is refused');
  await scan(P(7102)[0]);
  ok(/not marked cut yet/.test(await toast()), 'a door not marked cut is refused: ' + await toast());
  await page.click(`[data-door="${s[8]}"]`); await page.waitForTimeout(700);
  ok((await page.$$('.d.done')).length === 9, '9 doors green after 8 scans and a tap');
  await page.click(`[data-door="${s[8]}"]`); await page.waitForTimeout(700);
  ok((await page.$$('.d.done')).length === 8 && /Taken back/.test(await toast()), 'tap a green door takes it back');
  ok(/8 of 10 sanded/.test(await page.textContent('.ph .p')), 'header counts 8 of 10 sanded');
  await scan(P(7103)[0]); await scan(P(7103)[1]);
  ok(/12028/.test(await page.textContent('.ph .t')), 'a scan from another order opens that order');
  await page.click('[data-open="7101"]'); await page.waitForTimeout(300);
  await shot('4-initial-sand-built.png');

  // prime
  await page.click('[data-tab="prime"]'); await page.waitForTimeout(300);
  ok((await page.$$('[data-move="prime"]')).length === 2, 'Ready To Prime lists the 2 orders');
  ok((await focused()) === 'scanbox', 'cursor in Ready to scan after a tab change');
  ok(/2 doors not initial sanded yet/.test(await page.textContent('.wrap')), 'warns that 2 Smith doors stay behind');
  await scan(s[9]);
  ok(/Prime moves whole orders/.test(await toast()), 'a scan on Prime explains where to scan');
  await page.click('[data-move="prime"][data-order="7103"]'); await page.waitForTimeout(800);
  ok(/2 doors on job 12028 primed/.test(await toast()), 'prime button: ' + await toast());
  ok((await focused()) === 'scanbox', 'cursor in Ready to scan after an order button');
  await page.click('[data-move="prime"][data-order="7101"]'); await page.waitForTimeout(800);
  ok((await page.$$('[data-move="paint"]')).length === 0, 'the Prime tab has no paint buttons');
  ok((await page.$$('[data-undo]')).length === 2, 'Prime Done Today shows the 2 prime moves');
  await shot('5-prime-tab.png');
  await page.click('[data-tab="paint"]'); await page.waitForTimeout(300);
  ok((await page.$$('[data-move="paint"]')).length === 0, 'nothing on Ready To Paint before Final Sand');
  ok((await page.$$('[data-move="prime"]')).length === 0, 'the Paint tab has no prime buttons');

  // final sand
  await page.click('[data-tab="final"]'); await page.waitForTimeout(300);
  ok((await page.textContent('#n-final')) === '10', 'Final Sand tab counts 10 primed doors');
  await scan(P(7103)[0]); await scan(P(7103)[1]);
  ok(/final sanded/.test(await toast()), 'scan marks final sanded: ' + await toast());
  await scan(s[9]);
  ok(/not primed yet/.test(await toast()), 'a door not primed is refused: ' + await toast());
  await page.click('[data-open="7101"]'); await page.waitForTimeout(300);
  for (const id of s.slice(0, 4)) { await page.click(`[data-door="${id}"]`); await page.waitForTimeout(600); }
  ok(/4 of 10 final sanded/.test(await page.textContent('.ph .p')), 'taps: 4 of 10 final sanded');
  await shot('6-final-sand-built.png');

  // paint
  await page.click('[data-tab="paint"]'); await page.waitForTimeout(300);
  await page.click('[data-move="paint"][data-order="7103"]'); await page.waitForTimeout(800);
  ok(/2 doors on job 12028 painted/.test(await toast()), 'paint button: ' + await toast());
  ok(/6 doors not final sanded yet/.test(await page.textContent('.wrap')), 'paint warns 6 Smith doors stay behind');
  await shot('7-paint-tab.png');
  ok((await page.$$('[data-undo]')).length === 1, 'Paint Done Today shows only the paint move, with Undo');
  await page.click('[data-undo]'); await page.waitForTimeout(800);
  ok((await page.$$('[data-move="paint"][data-order="7103"]')).length === 1, 'Undo puts 12028 back to Ready To Paint');
  await page.click('[data-move="paint"][data-order="7103"]'); await page.waitForTimeout(800);

  // QC
  await page.click('[data-tab="qc"]'); await page.waitForTimeout(300);
  ok((await page.textContent('#n-qc')) === '2', 'QC tab counts 2 doors');
  const w = P(7103);
  await scan(w[0]);
  ok(/passed QC/.test(await toast()), 'scan passes a door: ' + await toast());
  await scan(s[0]);
  ok(/not painted yet/.test(await toast()), 'a final sanded door cannot pass QC: ' + await toast());
  await page.click('[data-open="7103"]'); await page.waitForTimeout(300);
  await page.click(`[data-fail="${w[1]}"]`); await page.waitForTimeout(200);
  await page.tap('#why'); ok(await editable(), 'the fail card note can still be typed in');
  await page.fill('#why', 'run on edge');
  await shot('8-qc-fail-card.png');
  await page.click('[data-go]'); await page.waitForTimeout(800);
  ok(!(await editable()), 'after the fail card the keyboard has nothing to stay open on');
  ok(/sent back to repaint/.test(await toast()), 'fail to repaint: ' + await toast());
  ok(/REPAINT: run on edge/.test(await page.textContent('.grid')), 'tile shows REPAINT with the note');
  await shot('9-qc-built.png');
  await page.click('[data-tab="final"]'); await page.waitForTimeout(300);
  await page.click('[data-open="7103"]'); await page.waitForTimeout(300);
  ok(/REPAINT: run on edge/.test(await page.textContent('.grid')), 'repaint door is back on Final Sand, flagged');
  await page.click(`[data-door="${w[1]}"]`); await page.waitForTimeout(700);
  await page.click('[data-tab="paint"]'); await page.waitForTimeout(300);
  ok(/1 door back for repaint/.test(await page.textContent('.wrap')), 'then on Ready To Paint, flagged as a repaint');
  // Passed tab (Tools 3.96, Andrew 22 Dec): search, then Move Back
  await page.click('[data-tab="passed"]'); await page.waitForTimeout(400);
  ok((await page.textContent('#n-passed')) === '1', 'Passed tab counts 1 door passed today');
  ok((await page.$$(`[data-back="${w[0]}"]`)).length === 1, 'the passed 12028 door is listed with Move Back');
  ok(!(await page.$('[data-key="Q"]')), 'no keys drawn on the page (Andrew: use the iPad keyboard)');
  ok(await page.$eval('#pfind', e => e.tagName === 'INPUT' && e.type === 'search'), 'the search is a normal search box');
  await page.tap('#pfind'); await page.keyboard.type('wong'); await page.waitForTimeout(200);
  ok(await page.evaluate(() => document.activeElement.id === 'pfind'), 'typing stays in the search box');
  ok(/^\s*$/.test(await page.textContent('#scanbox')), 'typed search letters do not go to the scan box');
  ok(/1 Passed Door Found/.test(await page.textContent('.wrap')), 'search WONG finds the door');
  await page.fill('#pfind', ''); await page.keyboard.type('smith'); await page.waitForTimeout(5000);
  ok(await page.evaluate(() => document.activeElement.id === 'pfind'), 'the search keeps the cursor through a reload');
  ok(/No passed door matches/.test(await page.textContent('.wrap')), 'search SMITH finds no passed door');
  await page.click('[data-key="clear"]'); await page.waitForTimeout(100);
  await shot('10-passed-tab.png');
  await scan(w[0]);
  ok(!!(await page.$('.tip [data-to="qc_back"]')), 'scanning the sticker on Passed opens Move Back');
  ok(await page.$eval('.tip [data-go]', e => e.disabled), 'Move Back waits until why is picked');
  await page.click('.tip [data-why="Damaged"]');
  await page.fill('#why', 'chip on edge');
  await shot('11-move-back-card.png');
  await page.click('.tip [data-go]'); await page.waitForTimeout(900);
  ok(/sent back to QC/.test(await toast()), 'move back: ' + await toast());
  ok((await page.$$(`[data-back="${w[0]}"]`)).length === 0, 'the door leaves the Passed list');
  await page.click('[data-tab="qc"]'); await page.waitForTimeout(300);
  await page.click('[data-open="7103"]'); await page.waitForTimeout(300);
  ok(/SENT BACK: Damaged: chip on edge/.test(await page.textContent('.grid')), 'QC shows the door again, flagged SENT BACK');
  ok((await page.$$(`[data-pass="${w[0]}"]`)).length === 1, 'and it can be passed again');
  await shot('12-qc-sent-back.png');
  const marks = sql(`select string_agg(step || ':' || state, ' ' order by id) from finish_marks`);
  ok(!/written/.test(marks), 'nothing written to Access: every mark waits (' + marks.split(' ').length + ' marks)');
  await b.close();
  console.log(fails.length ? '\n' + fails.length + ' FAILED' : '\nall passed');
  process.exit(fails.length ? 1 : 0);
})();
