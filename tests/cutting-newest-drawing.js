// Cutting screen: a drawing PDF replaced in the job folder must show on a
// screen that is already open (Andrew 21 Dec 2026). The real page in
// Chromium, every Supabase answer made up here. Never touches Supabase.
//   node tests/cutting-newest-drawing.js [other cutting/index.html to test]
const { chromium } = require('playwright');
const { PDFDocument } = require('pdf-lib');
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..', 'tools-site');
const PAGE = process.argv[2] || path.join(ROOT, 'cutting', 'index.html');
const day = (() => { const d = new Date(); return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0'); })();
const order = { access_order_id: 7001, order_no: '5001', client: 'Test, Order', cut_date: day, order_status: 'In Production', folder_found: true,
  lines: [{ id: 1, opening: '1', location: 'Bedroom', type_id: 2, type: 'Double Swing', qty: 1, order_w: 30, order_h: 80, status: 'Received',
    panels: [{ id: 11, number: 1, position: 'A', active: true, style: 'Flat' }] }] };
async function pdf(word) { const d = await PDFDocument.create(); const p = d.addPage([400, 500]); p.drawText('Astragal: ' + word, { x: 40, y: 300 }); return Buffer.from(await d.save()); }
let failed = 0; const check = (ok, m) => { console.log((ok ? 'ok    ' : 'FAIL  ') + m); if (!ok) failed++; };

(async () => {
  let rev = 1, sha = 'aaa', body = await pdf('0.125'); const newer = await pdf('0.5'); const asked = [];
  const b = await chromium.launch(), pg = await b.newPage({ viewport: { width: 1600, height: 1000 } });
  pg.on('pageerror', e => { console.log('page error: ' + e.message); });
  await pg.route('**/*', async r => {
    const u = new URL(r.request().url()), J = x => r.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(x) });
    if (u.hostname === 'tools.test') {
      if (u.pathname === '/gate.js') return r.fulfill({ contentType: 'text/javascript', body:
        "window.GIDCAuth={load:function(){},signOut:function(){},needed:function(){return false},gate:function(o){},whoami:function(){return Promise.resolve({role:'admin'})},api:function(p,o){return fetch('https://sb.test'+p,o||{})},user:function(){return {id:'x'}},role:function(){return 'admin'},headers:function(){return {}},ready:function(f){f&&f();return Promise.resolve()}};" });
      const f = u.pathname === '/cutting/' ? PAGE : path.join(ROOT, u.pathname);
      return fs.existsSync(f) && fs.statSync(f).isFile() ? r.fulfill({ path: f }) : r.fulfill({ status: 404, body: '' });
    }
    if (u.pathname.includes('/storage/')) { asked.push(u.search); return r.fulfill({ status: 200, contentType: 'application/pdf', body, headers: { 'access-control-allow-origin': '*', 'cache-control': 'max-age=3600' } }); }
    if (u.pathname.endsWith('/cut_state')) return J([{ revision: rev, last_seen: new Date().toISOString() }]);
    if (u.pathname.endsWith('/cut_orders')) return J([order]);
    if (u.pathname.endsWith('/cut_files')) return J([{ path: '7001/1.pdf', sha }]);
    return J([]);
  });
  // the page looks for changes by itself every 5 seconds; nothing is reloaded below
  await pg.addInitScript(() => localStorage.setItem('gidc:cutting', JSON.stringify({ open: { L: 7001, R: null } })));
  await pg.goto('https://tools.test/cutting/');
  const canvas = pg.locator('#sheetL canvas');
  await canvas.waitFor({ timeout: 15000 });
  const pix = () => canvas.evaluate(c => c.toDataURL());
  const bar = () => pg.locator('#drawL [data-ast]').textContent();
  await pg.waitForTimeout(500);
  const before = await pix(), barBefore = await bar(), n = asked.length;
  check(n === 1, 'the first drawing opens, downloaded once');
  rev++; await pg.waitForTimeout(6000);
  check(asked.length === n, 'an unchanged drawing is not downloaded again');
  body = newer; sha = 'bbb'; rev++;
  await pg.waitForTimeout(7000);
  check(asked.length === n + 1 && asked[n].includes('bbb'), 'the replaced drawing is downloaded, by its new fingerprint');
  check(await pix() !== before, 'the replaced drawing is on the screen, page never reloaded');
  check(await bar() !== barBefore, 'the astragal comes from the new drawing (' + barBefore + ' to ' + await bar() + ')');
  if (process.env.SHOT) await pg.screenshot({ path: process.env.SHOT });
  await b.close(); process.exit(failed ? 1 : 0);
})();
