// Finishing size check at Initial Sand (Andrew 26 Dec 2026) end to end: the
// real page in Chromium at iPad size, talking to the REAL SQL on the
// throwaway local Postgres (socket /tmp/pg, port 5499). Run
// sql/tests/finishing-size-check.sh first (it builds database "t" with
// cutting, finishing and finishing-size-check). Never touches Supabase.
//   node tests/finishing-size-check.js [shots folder]
const { chromium } = require('playwright');
const { execFileSync } = require('child_process');
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..', 'tools-site');
const SHOTS = process.argv[2] || null;
const SHOP = "md5('manufacturing')::uuid", BOSS = "md5('boss')::uuid";
let WHO = SHOP;   // who the page is signed in as (the QC Hold tab is admins only)
function sql(q, asShop) {
  const pre = asShop ? `set role authenticated; select set_config('request.jwt.claim.sub', ${WHO}::text, false) \\g /dev/null\n` : '';
  return execFileSync('psql', ['-h', '/tmp/pg', '-p', '5499', '-U', 'postgres', '-X', '-q', '-tA', 't'], { input: pre + q + ';\n' }).toString().trim();
}
const lit = s => "'" + String(s).replace(/'/g, "''") + "'";
const today = new Date(), d = n => { const x = new Date(today); x.setDate(x.getDate() + n); return x.toISOString().slice(0, 10); };
let pid = 30000, lid = 9600;
function line(opening, type_id, type, w, h, qty, extra) {
  const n = type_id === 3 ? qty * 2 : qty, ps = [];
  for (let i = 0; i < n; i++) ps.push({ id: ++pid, number: Number(opening), position: String.fromCharCode(65 + i), active: (type_id === 2 || type_id === 8) ? i === 1 : false, style: '2 Panel Shaker' });
  return Object.assign({ id: ++lid, opening, type_id, type, qty, order_w: w, order_h: h, colour: 'Simply White OC-117', status: 'Order Pending', panels: ps }, extra || {});
}
const L = {
  swing: line('1', 1, 'Single Swing', 30, 80, 1),
  ast: line('3', 8, 'Double Swing AST', 24, 80, 2, { astragal: true }),
  bifold: line('4', 3, 'BiFold', 30, 80, 1, { open_w: 30, open_h: 80.5 }),
  bypass: line('5', 4, 'ByPass', 36, 80, 2, { cut_w: 36, cut_h: 80, handle_type_id: 6, handle_type: 'Finger Pull Round', valance: 72, bump_stops: true, bump_l: 79.75, bump_r: 79.75, open_w: 72, open_h: 80.5 })
};
const orders = [{ order_id: 7201, order_no: '12045', client: 'Smith, Jane', cut_date: d(-1), lines: Object.values(L) }];
sql(`set role service_role; select cut_load(${lit(JSON.stringify(orders))}::jsonb, ${lit(d(-84))}, ${lit(d(28))}) \\g /dev/null`);
sql(`update cut_state set last_seen = now() where id = 1`);
sql(`insert into auth.users(id,email) select ${BOSS},'boss@x.ca' where not exists (select 1 from auth.users where id = ${BOSS})`);
sql(`update profiles set name='Andrew', role='admin' where id=${BOSS}`);
sql(`create table if not exists production_board_lines (access_order_id int, step text, day date)`);
sql(`grant select on production_board_lines to authenticated`);
for (const l of Object.values(L)) for (const p of l.panels) sql(`select cut_scan(${lit(p.id)})`, true);
for (const c of ['V', 'L', 'R']) sql(`select cut_scan(${lit(L.bypass.id + c)})`, true);

function rest(url, body) {
  const u = new URL(url), p = u.pathname;
  if (p.startsWith('/functions/v1/')) return JSON.stringify({ ok: true, sent: 1 });
  if (p.startsWith('/rest/v1/rpc/')) {
    const fn = p.slice(13), a = JSON.parse(body || '{}');
    const args = Object.keys(a).map(k => `${k} => ${a[k] === null ? 'null' : typeof a[k] === 'number' ? a[k] : typeof a[k] === 'object' ? lit(JSON.stringify(a[k])) + '::jsonb' : lit(a[k])}`).join(', ');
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
  const ord = /^finish_(trim_)?marks$/.test(table) ? ' order by made_at desc, id desc' : '';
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
      if (u.pathname.startsWith('/storage/')) return r.fulfill({ status: 404, body: '' });
      return r.fulfill({ status: 200, contentType: 'application/json', body: rest(u.href, r.request().postData()) });
    }
    if (u.pathname === '/gate.js') return r.fulfill({ contentType: 'text/javascript', body:
      "window.GIDCAuth={load:function(){},whoami:function(){return Promise.resolve({role:window.__role||'manufacturing'});},api:function(p,o){o=o||{};return fetch('https://api.test'+p,{method:o.method||'GET',body:o.body});}};" });
    if (u.pathname === '/guard.js') return r.fulfill({ contentType: 'text/javascript', body: '' });
    const f = path.join(ROOT, u.pathname.endsWith('/') ? u.pathname + 'index.html' : u.pathname);
    if (fs.existsSync(f)) return r.fulfill({ path: f });
    return r.fulfill({ status: 404, body: '' });
  });
  const shot = async n => { if (SHOTS) await page.screenshot({ path: path.join(SHOTS, n) }); };
  const scan = async code => { await page.keyboard.type(String(code)); await page.keyboard.press('Enter'); await page.waitForTimeout(800); };
  const toast = () => page.textContent('#toast');
  const card = () => page.evaluate(() => { const c = document.querySelector('.szc'); return c ? c.innerText : ''; });
  const tap = async sel => { await page.click(sel); await page.waitForTimeout(150); };
  const typeInches = async (whole, eighth) => { for (const ch of String(whole)) await tap(`.szc [data-dig="${ch}"]`); await tap(`.szc [data-fr="${eighth}"]`); };
  const stage = id => sql(`select finish_stage(${id})`);

  await page.goto('https://tools.test/finishing/');
  await page.waitForSelector('.o');
  const A = L.bypass.panels[0].id, B = L.bypass.panels[1].id;

  // 1. bypass door A: nothing shows the drawing size before it is measured
  await scan(A);
  ok(!!(await page.$('.szc')), 'a sand scan opens the size check');
  let t = await card();
  ok(!/Drawing|36"|80"|34 15\/16|1 5\/16/.test(t), 'no drawing size anywhere before measuring');
  await shot('40-size-check-height.png');
  await typeInches(80, 0);
  await typeInches(35, 6);
  t = await card();
  ok(/does not match the drawing/.test(t) && !/36"/.test(t), 'a first miss says measure again, without the size: ' + t.slice(0, 80).replace(/\n/g, ' '));
  await shot('41-size-check-measure-again.png');
  await typeInches(36, 0);
  await tap('.szc [data-yn="1"]');
  await shot('42-size-check-bore-height.png');
  await typeInches(34, 7);
  await shot('43-size-check-backset.png');
  await typeInches(1, 3);
  ok(!(await page.$eval('.szc [data-save]', e => e.disabled)), 'Save is ready when every box is good');
  await tap('.szc [data-save]'); await page.waitForTimeout(700);
  ok(/checked and initial sanded/.test(await toast()) && stage(A) === '2', 'door A saved and initial sanded: ' + await toast());
  ok(sql(`select count(*) from finish_size_checks where panel_id = ${A} and result = 'pass'`) === '1', 'the check is kept');

  // 2. door B: off twice -> the drawing size shows with Quality Hold
  await scan(B);
  await typeInches(80, 0);
  await typeInches(35, 6); await typeInches(35, 6);
  t = await card();
  ok(/Still Off/.test(t) && /36"/.test(t) && /Quality Hold/.test(t), 'off twice shows the drawing size and Quality Hold');
  await shot('44-size-check-still-off.png');
  await tap('.szc [data-hold]'); await page.waitForTimeout(700);
  ok(/Quality Hold/.test(await toast()) && stage(B) === '7', 'door B on Quality Hold: ' + await toast());
  ok(sql(`select problem from finish_size_checks where panel_id = ${B}`).includes('Width measured 35 3/4'), 'the hold says what was off: ' + sql(`select problem from finish_size_checks where panel_id = ${B}`));
  ok(!(await page.$(`[data-unhold="${B}"]`)) && /admin clears it on the QC Hold tab/.test(await page.textContent('#main')), 'Initial Sand has no Off Hold: an admin clears it on the QC Hold tab');
  ok(await page.$eval('#t-hold', e => getComputedStyle(e).display === 'none'), 'the QC Hold tab is hidden from a non admin');
  await shot('45-size-check-hold-tile.png');
  // the admin QC Hold tab (Andrew 26 Dec): only admins take a door off hold
  WHO = BOSS;
  await page.addInitScript(() => { window.__role = 'admin'; });
  await page.reload(); await page.waitForSelector('.o');
  await tap('[data-tab="hold"]'); await page.waitForTimeout(400);
  const hq = await page.textContent('#main');
  ok(/On Quality Hold/.test(hq) && /SIZE CHECK/.test(hq) && /Width/.test(hq) && /measured 35 3\/4/.test(hq), 'QC Hold lists door B with the reason and the sizes measured: ' + hq.slice(0, 160).replace(/\s+/g, ' '));
  ok(!!(await page.$(`[data-miscut="${B}"]`)), 'QC Hold offers Send To Cutting As Mis Cut');
  ok((await page.textContent('#n-hold')).trim() === '1', 'the tab counts 1 on hold');
  await shot('51-qc-hold-tab.png');
  await tap(`[data-unhold="${B}"]`); await page.waitForTimeout(700);
  ok(stage(B) === '1', 'Off Hold: Check Again puts it back to Cut, to check again');
  ok(/Nothing is on hold/.test(await page.textContent('#main')), 'QC Hold is empty again');
  WHO = SHOP;
  await page.addInitScript(() => { window.__role = 'manufacturing'; });
  await page.reload(); await page.waitForSelector('.o');
  await tap('[data-tab="sand"]');

  // 3. a swing door: the hinge engraving
  await scan(L.swing.panels[0].id);
  t = await card();
  ok(/SMI 1/.test(t), 'swing door shows the hinge engraving SMI 1');
  await shot('46-hinge-check.png');
  await tap('.szc [data-yn="1"]'); await tap('.szc [data-save]'); await page.waitForTimeout(700);
  ok(stage(L.swing.panels[0].id) === '2', 'hinge Yes sands the swing door');

  // 4. double swing AST passive: hinge, astragal installed, flush bolt, stem width
  const pas = L.ast.panels.find(p => !p.active).id;
  await page.click('[data-tab="sand"]'); await scan(pas); await page.waitForTimeout(500);
  t = await card();
  ok(/Astragal Installed/.test(t) && /Flush Bolt/.test(t) && /Astragal Width/.test(t), 'passive AST door asks astragal, flush bolt, stem width');
  await tap('.szc [data-yn="1"]');
  await tap('.szc [data-yn="1"]');
  await tap('.szc [data-yn="1"]');
  await shot('47-astragal-stem.png');
  await tap('.szc [data-stem="3"]');
  await tap('.szc [data-save]'); await page.waitForTimeout(700);
  ok(stage(pas) === '2', 'astragal check saved');

  // 5. trim: valance No twice -> remake at Cutting; bump stop Yes
  await scan(L.bypass.id + 'V');
  t = await card();
  ok(/Valance should be/.test(t) && /72"/.test(t), 'trim shows its size with Yes or No');
  await shot('48-trim-check.png');
  await tap('.szc [data-yn="0"]'); await tap('.szc [data-yn="0"]');
  await tap('.szc [data-remake]'); await page.waitForTimeout(700);
  ok(/remake/.test(await toast()), 'valance goes back to Cutting: ' + await toast());
  ok(!!(await page.$(`[data-trim="${L.bypass.id}V"] .why`)), 'the valance tile says REMAKE AT CUTTING');
  await scan(L.bypass.id + 'L'); await tap('.szc [data-yn="1"]'); await page.waitForTimeout(700);
  ok(/initial sanded/.test(await toast()), 'bump stop left checked and sanded');
  await shot('49-sand-tab-with-trim.png');

  // 6. prime moves the trim with the doors; final sand by scan
  await page.click('[data-tab="prime"]'); await page.waitForTimeout(300);
  const btn = await page.textContent(`[data-move="prime"][data-order="7201"]`);
  ok(/Trim/.test(btn), 'the prime button counts the trim: ' + btn);
  await page.click(`[data-move="prime"][data-order="7201"]`); await page.waitForTimeout(700);
  ok(/trim piece/.test(await toast()), 'prime moved the trim: ' + await toast());
  await page.click('[data-tab="final"]'); await page.waitForTimeout(300);
  await scan(L.bypass.id + 'L');
  ok(/final sanded/.test(await toast()), 'trim final sanded by scan: ' + await toast());
  // the QC tab never offers Pass on a size held door
  await b.close();
  console.log(fails.length ? '\n' + fails.length + ' FAILED' : '\nall passed');
  process.exit(fails.length ? 1 : 0);
})();
