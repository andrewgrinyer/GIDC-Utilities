// Painting team role (Tools 3.50) in the real pages: the tools landing page,
// Finishing and the Sanding Supplies list, driven in Chromium with the REAL
// gate.js and guard.js, talking to the REAL sql on the throwaway local
// Postgres (socket /tmp/pg, port 5499; run sql/tests/painting-role.sh first so
// database "t" has the files and the logins). Never touches Supabase.
//   node tests/sanding-role.js [shots folder]
const { chromium } = require('playwright');
const { execFileSync } = require('child_process');
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..', 'tools-site');
const SHOTS = process.argv[2] || null;
const SUPA = 'baakegbtuygtldksmant.supabase.co';

function lit(s) { return "'" + String(s).replace(/'/g, "''") + "'"; }
function sql(q, who) {
  const pre = who ? `set role authenticated; select set_config('request.jwt.claim.sub', md5(${lit(who)})::uuid::text, false) \\g /dev/null\n` : '';
  return execFileSync('psql', ['-h', '/tmp/pg', '-p', '5499', '-U', 'postgres', '-X', '-q', '-tA', '-v', 'ON_ERROR_STOP=1', 't'],
    { input: pre + q + ';\n', stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim();
}
const uid = n => sql(`select md5(${lit(n)})::uuid`);

// one more order, cut, so there is something to sand
sql(`set role service_role; select cut_load(${lit(JSON.stringify([
  { order_id: 4955, order_no: '4953', client: 'Test, A', cut_date: '2026-12-18', lines: [
    { id: 8598, opening: '6', type_id: 4, qty: 2, bump_stops: true, valance: 48, status: 'Order Pending',
      panels: [{ id: 15372, position: 'A' }, { id: 15373, position: 'B' }] }] },
  { order_id: 4960, order_no: '4958', client: 'Sander, Test', cut_date: '2026-12-19', lines: [
    { id: 8610, opening: '1', type_id: 1, type: 'Single Swing', qty: 1, order_w: 30, order_h: 80, colour: 'White', status: 'Order Pending',
      panels: [{ id: 15400, position: 'A', style: 'Flat Slab' }] }] }]))}::jsonb, '2026-12-14', '2027-01-08') \\g /dev/null`);
sql(`update cut_state set last_seen = now() where id = 1`);
try { sql(`select cut_scan('15400')`, 'manufacturing'); } catch (e) {}


// the stand in for Supabase: the bearer token names the login
function rest(url, method, body, auth) {
  const who = (auth || '').replace(/^Bearer tok-/, '') || null;
  const u = new URL(url), p = u.pathname;
  if (p.startsWith('/rest/v1/rpc/')) {
    const fn = p.slice(13), a = JSON.parse(body || '{}');
    const args = Object.keys(a).map(k => `${k} => ${a[k] === null ? 'null' : typeof a[k] === 'number' ? a[k] : lit(a[k])}`).join(', ');
    return sql(`select to_json(${fn}(${args}))`, who);
  }
  const table = p.slice(9), cols = u.searchParams.get('select') || '*';
  if (/[(!]/.test(cols)) return '[]';            // embedded reads: not needed here
  const where = [];
  for (const [k, v] of u.searchParams) {
    if (k === 'select' || k === 'order') continue;
    const m = v.match(/^(eq|gte|in)\.(.*)$/); if (!m) continue;
    if (m[1] === 'eq') where.push(`${k} = ${lit(m[2])}`);
    if (m[1] === 'gte') where.push(`${k} >= ${lit(m[2])}`);
    if (m[1] === 'in') where.push(`${k} in (${m[2].slice(1, -1).split(',').map(lit).join(',')})`);
  }
  return sql(`select coalesce(json_agg(x), '[]') from (select ${cols} from ${table}${where.length ? ' where ' + where.join(' and ') : ''}) x`, who);
}

(async () => {
  const fails = [];
  const ok = (c, m) => { console.log((c ? 'ok   ' : 'FAIL ') + m); if (!c) fails.push(m); };
  const b = await chromium.launch();
  async function as(who) {
    const ctx = await b.newContext({ viewport: { width: 1180, height: 820 }, deviceScaleFactor: SHOTS ? 2 : 1 });
    await ctx.addInitScript(([id, who]) => {
      if (!localStorage.getItem('gidc:session'))
        localStorage.setItem('gidc:session', JSON.stringify({ access_token: 'tok-' + who, refresh_token: 'x', user: { id, email: who + '@x.ca' } }));
      if (!localStorage.getItem('gidc:finishing')) localStorage.setItem('gidc:finishing', JSON.stringify({ tab: 'qc' }));
    }, [uid(who), who]);
    const page = await ctx.newPage();
    page.on('pageerror', e => fails.push(who + ' page error: ' + e.message));
    await page.route('**/*', async r => {
      const u = new URL(r.request().url());
      if (u.hostname === SUPA) {
        try {
          return r.fulfill({ status: 200, contentType: 'application/json',
            body: rest(u.href, r.request().method(), r.request().postData(), r.request().headers()['authorization']) });
        } catch (e) {
          const line = String(e.stderr || e.message).split('\n').find(l => /ERROR/.test(l)) || 'error';
          return r.fulfill({ status: 400, contentType: 'application/json', body: JSON.stringify({ message: line }) });
        }
      }
      if (u.hostname !== 'tools.test') return r.fulfill({ status: 404, body: '' });
      const f = path.join(ROOT, u.pathname.endsWith('/') ? u.pathname + 'index.html' : u.pathname);
      if (fs.existsSync(f)) return r.fulfill({ path: f });
      return r.fulfill({ status: 404, body: '' });
    });
    return page;
  }
  const shot = async (page, n) => { if (SHOTS) await page.screenshot({ path: path.join(SHOTS, n) }); };
  const visibleTabs = page => page.$$eval('.tabs button', e => e.filter(x => x.offsetParent !== null).map(x => x.dataset.tab));

  // ---- the painting login
  const s = await as('painting');
  await s.goto('https://tools.test/');
  await s.waitForSelector('.tile');
  const tiles = await s.$$eval('#grid .tile b', e => [...new Set(e.map(x => x.textContent))]).then(t => t.sort());
  ok(JSON.stringify(tiles) === JSON.stringify(['Company Dashboard', 'Door Inventory', 'Finishing', 'Order Supplies']),
     'tools page shows Company Dashboard, Door Inventory, Finishing, Order Supplies only (' + tiles.join(', ') + ')');
  await shot(s, 'painting-1-tools-page.png');

  await s.goto('https://tools.test/finishing/');
  await s.waitForSelector('.tabs button');
  await s.waitForTimeout(1200);
  ok(JSON.stringify(await visibleTabs(s)) === '["sand","prime","final","paint","qc"]', 'Finishing shows all five tabs');

  for (const u of ['/supplies/', '/supplies/order/?c=shop', '/supplies/order/?c=sanding', '/supplies/order/?c=packaging', '/paint/', '/inventory/', '/dashboard/']) {
    await s.goto('https://tools.test' + u);
    await s.waitForTimeout(900);
    ok(!/Not one of yours|Please sign in/.test(await s.textContent('body')), u + ' opens');
  }
  await s.goto('https://tools.test/supplies/order/?c=sanding');
  await s.waitForSelector('[data-card]');
  ok(await s.isVisible('#newitem') && await s.isVisible('#settings'), 'Order Supplies lists keep New item and Settings for the painter');

  for (const u of ['/cutting/', '/packing-screen/', '/receiving/', '/goback/', '/gobacks/', '/board/', '/production/', '/wholesale/', '/salesmap/']) {
    await s.goto('https://tools.test' + u);
    await s.waitForTimeout(800);
    ok(/Not one of yours/.test(await s.textContent('body')), u + ' says Not one of yours');
  }

  // ---- the sanding login is unchanged
  const z = await as('sanding');
  await z.goto('https://tools.test/');
  await z.waitForSelector('.tile');
  const zt = await z.$$eval('#grid .tile b', e => [...new Set(e.map(x => x.textContent))]).then(t => t.sort());
  ok(JSON.stringify(zt) === JSON.stringify(['Finishing', 'Sanding Supplies']), 'sanding still sees Finishing and Sanding Supplies only (' + zt.join(', ') + ')');

  // ---- the People screen offers Painting
  const a = await as('admin');
  await a.goto('https://tools.test/');
  await a.waitForSelector('.tile');
  const pick = await a.evaluate(() => typeof TEAM_PICK !== 'undefined' ? TEAM_PICK.map(r => TEAM_LABEL[r]) : null);
  ok(pick && pick.includes('Painting'), 'People screen team access list has Painting (' + (pick || []).join(', ') + ')');

  await b.close();
  console.log(fails.length ? '\n' + fails.length + ' FAILED' : '\nall passed');
  process.exit(fails.length ? 1 : 0);
})();
