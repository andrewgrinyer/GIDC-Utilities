// node tests/receiving-screen.js : drives tools-site/receiving/ with stand in data (no Supabase)
// Screenshots go to the folder given as the first argument (default /tmp).
const { chromium } = require('playwright');
const path = require('path');
const out = process.argv[2] || '/tmp';
const site = path.join(__dirname, '..', 'tools-site');
let id = 100, line = 10;
const L = (op, w, n, extra) => ({ id: line++, opening: String(op), type_id: 1, type: 'Single Swing', thick: '1 3/8', style: '1 Panel Shaker', order_w: w, order_h: 96, status: 'Ordered',
  panels: Array.from({ length: n }, (_, k) => ({ id: id++, position: n > 1 ? 'AB'[k] : 'A' })), ...extra });
const ORDERS = [{ access_order_id: 5288, order_no: '5288', last_name: 'CDC Mukhopadhyaya', first_name: '1110', client: 'CDC Mukhopadhyaya, 1110', order_status: 'Ordered', sales_date: '2026-06-20',
  lines: [L(1, 26, 1), L(2, 28, 1), L(3, 28, 1), L(4, 28, 1), L(5, 30, 1), L(6, 30, 1), L(7, 28, 1), L(8, 28, 1), L(9, 28, 1), L(10, 30, 1), L(11, 32, 1), L(12, 32, 1), L(13, 32, 1),
          L(14, 32, 1), L(15, 32, 1), L(16, 32, 1), L(17, 32, 1), L(18, 32, 1), L(19, 36, 1), L(20, 36, 1), L(21, 24, 1)] },
  { access_order_id: 4952, order_no: '4950', last_name: 'Shams', first_name: 'Cimi', address1: '77 Birdstone Crescent,', client: 'Shams, Cimi', order_status: 'Order Sent', sales_date: '2026-09-01',
    lines: [{ id: 901, opening: '1', product: 3, type_id: 4, type: 'ByPass', open_w: 42.75, open_h: 80.25, status: 'Order Pending', style: 'Glissade Square', panels: [{ id: 9011, position: 'A' }, { id: 9012, position: 'B' }] },
            { id: 902, opening: '2', product: 3, type_id: 4, type: 'ByPass', open_w: 43.625, open_h: 80.375, status: 'Order Pending', style: 'Glissade Square', panels: [{ id: 9021, position: 'A' }, { id: 9022, position: 'B' }] }] },
  { access_order_id: 5100, order_no: '5100', last_name: 'SFD Andruczyk', first_name: '2685', client: 'SFD Andruczyk, 2685', order_status: 'In Production', lines: [L(1, 30, 1)] }];
const READ = { supplier: 'Elmira Door + Trim', slip_no: '32161', slip_date: '2026-07-10', po: 'CDC MUKHOPADHYAYA 1110', lines: [
  { ordered: 1, invoiced: 1, description: 'Door 1-3/8 x 2/2 x 8/0 1-Panel Primed Shaker #8401' },
  { ordered: 6, invoiced: 6, description: 'Door 1-3/8 x 2/4 x 8/0 1-Panel Primed Shaker #8401' },
  { ordered: 3, invoiced: 2, description: 'Door 1-3/8 x 2/6 x 8/0 1-Panel Primed Shaker #8401' },
  { ordered: 8, invoiced: 8, description: 'Door 1-3/8 x 2/8 x 8/0 1-Panel Primed Shaker #8401' },
  { ordered: 1, invoiced: 1, description: 'Door 1-3/8 x 2/10 x 8/0 1-Panel Primed Shaker #8401' },
  { ordered: 2, invoiced: 2, description: 'Door 1-3/8 x 3/0 x 8/0 1-Panel Primed Shaker #8401' },
  { ordered: null, invoiced: null, description: 'HST (ON) on sales' }] };
let sent = null;
const STUB = `window.GIDCAuth = { load(){}, api(p, o){
  const J = (b, s) => Promise.resolve(new Response(JSON.stringify(b), { status: s || 200 }));
  if (p.startsWith('/rest/v1/recv_orders')) return J(${JSON.stringify(ORDERS)});
  if (p.startsWith('/rest/v1/recv_panels')) return J(window.__got || []);
  if (p.startsWith('/rest/v1/recv_slips')) return J(window.__slips || [{ id: 7, client: 'SFD Andruczyk, 2685', received: 4, backordered: 2, received_by_name: 'Kevin', received_at: '2026-12-19T14:10:00Z', state: 'written', slip_no: '32098' }]);
  if (p.startsWith('/rest/v1/recv_backorders')) return J([{ slip_id: 7, panel_id: 999, access_order_id: 5100 }]);
  if (p.startsWith('/rest/v1/recv_state')) return J([{ revision: 3, last_seen: new Date().toISOString() }]);
  if (p === '/functions/v1/receiving' && JSON.parse(o.body).action === 'damage_photo') { window.__photos = (window.__photos || 0) + 1; return J({ ok: true, project: '9', url: 'https://app.companycam.com/projects/9' }); }
  if (p === '/functions/v1/receiving' && JSON.parse(o.body).action === 'damage_email') { window.__mail = JSON.parse(o.body).slip; return J({ ok: true, sent: 2 }); }
  if (p === '/functions/v1/receiving') return new Promise(r => setTimeout(() => r(new Response(JSON.stringify({ photo: '2026-12-20/x.jpg', read: ${JSON.stringify(READ)} }))), 300));
  if (p === '/rest/v1/rpc/recv_receive') { window.__sent = JSON.parse(o.body); window.__got = window.__sent.p_panels.map(x => ({ panel_id: x }));
    window.__slips = [{ id: 8, client: 'CDC Mukhopadhyaya, 1110', received: window.__sent.p_panels.length, backordered: window.__sent.p_back.length, received_by_name: 'Kevin', received_at: new Date().toISOString(), state: 'new', slip_no: '32161' }];
    return J({ slip: 8, received: window.__sent.p_panels.length, already: 0, backordered: window.__sent.p_back.length, damaged: (window.__sent.p_damaged || []).length }); }
  return J({ error: 'not stubbed ' + p }, 404);
} };`;
(async () => {
  const b = await chromium.launch(); const pg = await b.newPage({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2 });
  let bad = 0; const ok = (w, c) => { console.log((c ? 'ok   ' : 'FAIL ') + w); if (!c) bad++; };
  pg.on('pageerror', e => { console.log('PAGE ERROR', e.message); bad++; });
  await pg.route('**/*', (r) => {
    const u = new URL(r.request().url());
    if (u.pathname === '/gate.js') return r.fulfill({ body: STUB, contentType: 'text/javascript' });
    if (u.pathname === '/guard.js') return r.fulfill({ body: '', contentType: 'text/javascript' });
    return r.fulfill({ path: path.join(site, u.pathname.endsWith('/') ? u.pathname + 'index.html' : u.pathname) });
  });
  await pg.goto('http://gidc.test/receiving/'); await pg.waitForSelector('[data-do=camera]');
  await pg.screenshot({ path: out + '/1-home.png', fullPage: true });
  ok('back order shown on home', (await pg.textContent('#app')).includes('SFD Andruczyk'));
  await pg.setInputFiles('#file', path.join(__dirname, '..', 'docs', 'receiving-mockup', 'sample-slip-crop.jpg'));
  const tr = Date.now(); await pg.waitForSelector('[data-do=receive]', { timeout: 60000 }); console.log('read on the page in', (Date.now() - tr) / 1000, 's');
  await pg.screenshot({ path: out + '/2-check.png', fullPage: true });
  const txt = await pg.textContent('#app');
  ok('order matched', txt.includes('CDC Mukhopadhyaya, 1110 · Job 5288'));
  ok('no back order on this slip (all shipped)', !txt.includes('Back Ordered: stays'));
  ok('34 wide not matched', txt.includes('1 Not Matched'));
  ok('P.O. read off the photo', txt.includes('CDC MUKHOPADHYAYA 1110'));
  ok('slip number read', txt.includes('Packing Slip 32161'));
  ok('button counts 20', (await pg.textContent('[data-do=receive]')).trim() === 'Receive 20 Doors');
  await pg.selectOption('select[data-add]', { label: await pg.$eval('select[data-add]', s => [...s.options].find(o => o.text.startsWith('Door 21')).text) });
  ok('hand picked door counts', (await pg.textContent('[data-do=receive]')).trim() === 'Receive 21 Doors');
  await pg.click('[data-do=receive]'); await pg.waitForSelector('.ok');
  const s = await pg.evaluate(() => window.__sent);
  ok('sent 21 received, 0 back', s.p_panels.length === 21 && s.p_back.length === 0 && s.p_order === 5288);
  await pg.screenshot({ path: out + '/3-done.png', fullPage: true });
  await pg.click('[data-do=home]'); await pg.waitForTimeout(300);
  ok('waiting for the server shown', (await pg.textContent('#app')).includes('Waiting for the server'));
  // GDL: a Concept SGA slip (Andrew 20 Dec), read for real on the page
  await pg.goto('http://gidc.test/receiving/'); await pg.waitForSelector('[data-do=camera]');
  await pg.setInputFiles('#file', path.join(__dirname, '..', 'docs', 'receiving-mockup', 'gdl-slip.jpg'));
  await pg.waitForSelector('[data-do=receive]', { timeout: 60000 });
  const gt = await pg.textContent('#app');
  ok('gdl: order matched', gt.includes('Shams, Cimi'));
  ok('gdl: sets shown by opening', gt.includes('GDL set · opening 42.75 x 80.25') && gt.includes('GDL set · opening 43.625 x 80.375'));
  ok('gdl: receive 4 doors', (await pg.textContent('[data-do=receive]')).trim() === 'Receive 4 Doors');
  await pg.screenshot({ path: out + '/4-gdl-check.png', fullPage: true });
  // damaged (Andrew 20 Dec): tap Door 2B twice (Back Ordered, then Damaged); note, photo to CompanyCam, then Receive sends p_damaged and the email
  const chip = () => pg.locator('[data-chip]', { hasText: 'Door 2B' });
  await chip().click(); await chip().click();
  ok('gdl: chip cycles to Damaged', (await chip().textContent()).includes('Damaged'));
  await pg.fill('[data-dnote]', 'Mirror cracked');
  const [fc] = await Promise.all([pg.waitForEvent('filechooser'), pg.click('[data-dphoto]')]);
  await fc.setFiles(path.join(__dirname, '..', 'docs', 'receiving-mockup', 'sample-slip-crop.jpg'));
  await pg.waitForFunction(() => document.body.textContent.includes('1 photo in CompanyCam'));
  ok('damaged: photo sent', (await pg.evaluate(() => window.__photos)) === 1);
  ok('damaged: button counts', (await pg.textContent('[data-do=receive]')).trim() === 'Receive 3 Doors, 1 Damaged');
  await pg.screenshot({ path: out + '/5-damaged.png', fullPage: true });
  await pg.click('[data-do=receive]'); await pg.waitForSelector('.ok');
  const gs = await pg.evaluate(() => window.__sent);
  ok('gdl: sent 3 received, 1 damaged with its note', JSON.stringify(gs.p_panels.slice().sort()) === JSON.stringify([9011, 9012, 9021]) && gs.p_order === 4952 &&
     gs.p_back.length === 0 && gs.p_damaged.length === 1 && gs.p_damaged[0].panel === 9022 && gs.p_damaged[0].note === 'Mirror cracked' && gs.p_damaged[0].door === 'Door 2B');
  await pg.waitForFunction(() => window.__mail === 8);
  await pg.waitForFunction(() => document.body.textContent.includes('Andrew sent.'));
  ok('damaged: email asked for and shown sent', true);
  await pg.screenshot({ path: out + '/6-damaged-done.png', fullPage: true });
  await b.close(); console.log(bad ? bad + ' FAILED' : 'all passed'); process.exit(bad ? 1 : 0);
})();
