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
sql(`delete from production_board_lines; insert into production_board_lines values (7101,'prime',${lit(d(1))}),(7101,'paint',${lit(d(4))}),(7102,'prime',${lit(d(1))}),(7103,'paint',${lit(d(0))})`);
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
    if (u.hostname === 'api.test') return r.fulfill({ status: 200, contentType: 'application/json', body: rest(u.href, r.request().postData()) });
    if (u.pathname === '/gate.js') return r.fulfill({ contentType: 'text/javascript', body:
      "window.GIDCAuth={load:function(){},api:function(p,o){o=o||{};return fetch('https://api.test'+p,{method:o.method||'GET',body:o.body});}};" });
    if (u.pathname === '/guard.js') return r.fulfill({ contentType: 'text/javascript', body: '' });
    const f = path.join(ROOT, u.pathname.endsWith('/') ? u.pathname + 'index.html' : u.pathname);
    if (fs.existsSync(f)) return r.fulfill({ path: f });
    return r.fulfill({ status: 404, body: '' });
  });
  const shot = async n => { if (SHOTS) await page.screenshot({ path: path.join(SHOTS, n) }); };
  const scan = async code => { await page.keyboard.type(String(code)); await page.keyboard.press('Enter'); await page.waitForTimeout(700); };
  const toast = () => page.textContent('#toast');

  await page.goto('https://tools.test/finishing/');
  await page.waitForSelector('.o');
  const names = await page.$$eval('.sched .o .n', e => e.map(x => x.textContent));
  ok(names.length === 3 && !names.some(n => /11800/.test(n)), 'Sanding list: the 3 recent orders, not the 40 day old one (' + names.join(' | ') + ')');
  ok(/12028/.test(names[0]) && /12045/.test(names[1]), 'sorted by Prime day, else cut day (12028 has no prime day, cut 3 days ago)');
  ok((await page.textContent('#n-sand')) === '14', 'Sanding tab counts 14 doors to sand');

  // sanding: scan, tap, already, trim, junk
  await page.click('[data-open="7101"]');
  const s = P(7101);
  for (const id of s.slice(0, 8)) await scan(id);
  ok(/sanded/.test(await toast()), 'scan marks a door sanded: ' + await toast());
  await scan(s[0]);
  ok(/already sanded/.test(await toast()), 'second scan says already sanded');
  await scan('abc');
  ok(/not a sticker/.test(await toast()), 'junk is refused');
  await page.click(`[data-door="${s[8]}"]`); await page.waitForTimeout(700);
  ok((await page.$$('.d.done')).length === 9, '9 doors green after 8 scans and a tap');
  await page.click(`[data-door="${s[8]}"]`); await page.waitForTimeout(700);
  ok((await page.$$('.d.done')).length === 8 && /Taken back/.test(await toast()), 'tap a green door takes it back');
  ok(/8 of 10 sanded/.test(await page.textContent('.ph .p')), 'header counts 8 of 10 sanded');
  await scan(P(7103)[0]); await scan(P(7103)[1]);
  ok(/12028/.test(await page.textContent('.ph .t')), 'a scan from another order opens that order');
  await page.click('[data-open="7101"]'); await page.waitForTimeout(300);
  await shot('4-sanding-built.png');

  // prime and paint
  await page.click('[data-tab="paint"]'); await page.waitForTimeout(300);
  ok((await page.$$('[data-move="prime"]')).length === 2, 'Ready To Prime lists the 2 orders with sanded doors');
  ok(/2 doors not sanded yet/.test(await page.textContent('.wrap')), 'warns that 2 Smith doors stay behind');
  await scan(s[9]);
  ok(/Scan doors on the Sanding or QC/.test(await toast()), 'a scan on Prime & Paint explains where to scan');
  await page.click('[data-move="prime"][data-order="7103"]'); await page.waitForTimeout(800);
  ok(/2 doors on job 12028 primed/.test(await toast()), 'prime button: ' + await toast());
  await page.click('[data-move="prime"][data-order="7101"]'); await page.waitForTimeout(800);
  await page.click('[data-move="paint"][data-order="7103"]'); await page.waitForTimeout(800);
  ok(/2 doors on job 12028 painted/.test(await toast()), 'paint button: ' + await toast());
  ok((await page.$$('[data-undo]')).length === 3, 'Done Today shows 3 moves with Undo');
  await shot('5-prime-and-paint-built.png');
  await page.click('[data-undo]'); await page.waitForTimeout(800);   // newest: the paint of 12028
  ok((await page.$$('[data-move="paint"][data-order="7103"]')).length === 1, 'Undo puts 12028 back to Ready To Paint');
  await page.click('[data-move="paint"][data-order="7103"]'); await page.waitForTimeout(800);

  // QC
  await page.click('[data-tab="qc"]'); await page.waitForTimeout(300);
  ok((await page.textContent('#n-qc')) === '2', 'QC tab counts 2 doors');
  const w = P(7103);
  await scan(w[0]);
  ok(/passed QC/.test(await toast()), 'scan passes a door: ' + await toast());
  await scan(s[0]);
  ok(/not painted yet/.test(await toast()), 'a primed door cannot pass QC: ' + await toast());
  await page.click('[data-open="7103"]'); await page.waitForTimeout(300);
  await page.click(`[data-fail="${w[1]}"]`); await page.waitForTimeout(200);
  await page.fill('#why', 'run on edge');
  await shot('6-qc-fail-card.png');
  await page.click('[data-go]'); await page.waitForTimeout(800);
  ok(/sent back to repaint/.test(await toast()), 'fail to repaint: ' + await toast());
  ok(/REPAINT: run on edge/.test(await page.textContent('.grid')), 'tile shows REPAINT with the note');
  await shot('7-qc-built.png');
  await page.click('[data-tab="paint"]'); await page.waitForTimeout(300);
  ok(/1 door back for repaint/.test(await page.textContent('.wrap')), 'repaint door is back on Ready To Paint, flagged');
  const marks = sql(`select string_agg(step || ':' || state, ' ' order by id) from finish_marks`);
  ok(!/written/.test(marks), 'nothing written to Access: every mark waits (' + marks.split(' ').length + ' marks)');
  await b.close();
  console.log(fails.length ? '\n' + fails.length + ' FAILED' : '\nall passed');
  process.exit(fails.length ? 1 : 0);
})();
