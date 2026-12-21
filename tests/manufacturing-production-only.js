// Tools 3.57 (Andrew 21 Dec 2026): "manufacturing staff should only have
// access to the manufacturing group". Drives the REAL tools landing page and
// every tool page in Chromium with the real gate.js and guard.js; Supabase is
// a stub that answers only the profile read. Checks which tiles each role sees
// and which pages let it in. Never touches Supabase.
//   node tests/manufacturing-production-only.js [shot.png]
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..', 'tools-site');
const SUPA = 'baakegbtuygtldksmant.supabase.co';
const SHOT = process.argv[2] || null;

const PRODUCTION = ['Go Back Required', 'Go Backs', 'Production Board', 'Cutting', 'Finishing', 'Packing', 'Receiving',
  'Ordered Items', 'Door Inventory', 'Order Supplies'];
const PAGES = ['board', 'cutting', 'finishing', 'packing-screen', 'receiving', 'ordered',
  'inventory', 'supplies', 'paint', 'supplies/order', 'production',
  'dashboard', 'goback', 'gobacks', 'schedule', 'prld', 'manual', 'invoice', 'wholesale',
  'estimate', 'exportdocs', 'packing', 'proliner', 'salesdeck', 'salesmap', 'webleads', 'value', 'quickbooks'];
const MFG_OPEN = ['board', 'cutting', 'finishing', 'packing-screen', 'receiving', 'ordered',
  'inventory', 'supplies', 'paint', 'supplies/order', 'production', 'goback', 'gobacks'];

(async () => {
  const fails = [];
  const ok = (c, m) => { console.log((c ? 'ok   ' : 'FAIL ') + m); if (!c) fails.push(m); };
  const b = await chromium.launch();
  async function ctxFor(role) {
    const ctx = await b.newContext({ viewport: { width: 1280, height: 900 }, deviceScaleFactor: 1 });
    await ctx.addInitScript(r => localStorage.setItem('gidc:session', JSON.stringify(
      { access_token: 'tok', refresh_token: 'x', user: { id: 'u-' + r, email: r + '@x.ca' } })), role);
    await ctx.route('**/*', async rt => {
      const u = new URL(rt.request().url());
      if (u.hostname === SUPA) {
        if (u.pathname === '/rest/v1/profiles' && /id=eq\.u-/.test(u.search))
          return rt.fulfill({ status: 200, contentType: 'application/json',
            body: JSON.stringify([{ id: 'u-' + role, name: role + ' person', role, active: true, measure_tech: false }]) });
        return rt.fulfill({ status: 200, contentType: 'application/json', body: '[]' });
      }
      if (u.hostname !== 'tools.test') return rt.fulfill({ status: 404, body: '' });
      let f = path.join(ROOT, decodeURIComponent(u.pathname));
      if (f.endsWith('/')) f += 'index.html';
      if (!fs.existsSync(f)) return rt.fulfill({ status: 404, body: '' });
      const ct = f.endsWith('.js') ? 'application/javascript' : f.endsWith('.html') ? 'text/html' : 'application/octet-stream';
      return rt.fulfill({ status: 200, contentType: ct, body: fs.readFileSync(f) });
    });
    return ctx;
  }
  async function tiles(role) {
    const ctx = await ctxFor(role), p = await ctx.newPage();
    await p.goto('https://tools.test/');
    await p.waitForTimeout(1500);
    const names = await p.$$eval('.tile b', els => els.map(e => e.textContent.trim()).filter(Boolean));
    if (SHOT && role === 'manufacturing') await p.screenshot({ path: SHOT, fullPage: true });
    await ctx.close();
    return [...new Set(names)];
  }
  async function opens(role, pg) {
    const ctx = await ctxFor(role), p = await ctx.newPage();
    await p.goto('https://tools.test/' + pg + '/' + (pg === 'supplies/order' ? '?c=paint' : ''));
    await p.waitForTimeout(900);
    const r = await p.evaluate(() => {
      const h = document.getElementById('gidc-hold');
      return { held: !!(h && h.parentNode), text: h ? h.textContent : '', bar: !!document.getElementById('gidc-bar') };
    });
    await ctx.close();
    return r.bar && !r.held;
  }

  const m = await tiles('manufacturing');
  console.log('manufacturing tiles: ' + m.join(', '));
  ok(PRODUCTION.every(n => m.includes(n)), 'manufacturing sees every Production tile');
  for (const n of ['Company Dashboard', 'Schedule Viewer', 'GIDC Quotation Utility',
    'Quotation Utility User Manual', 'GIDC Dealer Portal', 'Contract to QuickBooks', 'Wholesale Order to QuickBooks', 'Final Measure'])
    ok(!m.includes(n), 'manufacturing does not see ' + n);

  const u = await tiles('user');
  for (const n of ['Company Dashboard', 'Go Back Required', 'Go Backs', 'Schedule Viewer', 'Production Board', 'Cutting',
    'GIDC Dealer Portal', 'Contract to QuickBooks']) ok(u.includes(n), 'office staff (user) still sees ' + n);
  const s = await tiles('sales');
  for (const n of ['Company Dashboard', 'Go Backs', 'Schedule Viewer', 'Production Board', 'Sales Presentation'])
    ok(s.includes(n), 'sales still sees ' + n);
  const i = await tiles('installer');
  for (const n of ['Go Back Required', 'Go Backs', 'Schedule Viewer', 'Production Board', 'Door Inventory'])
    ok(i.includes(n), 'installer still sees ' + n);
  const pt = await tiles('painting');
  for (const n of ['Company Dashboard', 'Finishing', 'Order Supplies', 'Door Inventory'])
    ok(pt.includes(n), 'painting still sees ' + n);

  for (const pg of PAGES) {
    const o = await opens('manufacturing', pg);
    ok(o === MFG_OPEN.includes(pg), 'manufacturing ' + (MFG_OPEN.includes(pg) ? 'opens ' : 'is kept out of ') + pg);
  }
  for (const pg of ['dashboard', 'goback', 'gobacks', 'schedule', 'board', 'prld', 'manual', 'invoice'])
    ok(await opens('user', pg), 'office staff (user) still opens ' + pg);
  for (const pg of ['goback', 'gobacks', 'schedule', 'board'])
    ok(await opens('installer', pg), 'installer still opens ' + pg);

  await b.close();
  console.log(fails.length ? '\n' + fails.length + ' FAILED' : '\nall passed');
  process.exit(fails.length ? 1 : 0);
})();
