// The converter page in a real browser (Chromium), sign in skipped. Nothing leaves the machine.
//   node tests/prld-page.js        (SHOTS=dir saves a picture)
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const ROOT = path.join(__dirname, '..', 'tools-site'), FIX = path.join(__dirname, 'fixtures', 'prld');
const V = require(path.join(ROOT, 'prld', 'prld-convert.js'));
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if (p.endsWith('/')) p += 'index.html';
  if (p === '/gate.js' || p === '/guard.js') { r.setHeader('Content-Type', 'text/javascript'); return r.end(''); }
  const f = path.join(ROOT, p); if (!f.startsWith(ROOT) || !fs.existsSync(f)) { r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : 'text/html'); r.end(fs.readFileSync(f));
}).listen(8761);
let fails = 0; const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + String(got).slice(0, 300))); if (!ok) fails++; };
(async () => {
  const b = await chromium.launch(); const page = await b.newPage({ acceptDownloads: true });
  const errs = []; page.on('pageerror', e => errs.push(e.message));
  await page.goto('http://localhost:8761/prld/');
  await page.setInputFiles('#pick', [path.join(FIX, 'SANDERS_91.prld'), path.join(FIX, 'KOPPENWALLER_1880.xml'), path.join(FIX, 'presets', '1-test-preset-SMITH-from-order.xml')]);
  await page.waitForFunction(() => document.querySelectorAll('.item.ok, .item.bad').length === 3, null, { timeout: 15000 });
  const items = await page.$$eval('.item', x => x.map(i => ({ cls: i.className, text: i.innerText.replace(/\s+/g, ' ').slice(0, 160) })));
  check('three files converted, none failed', items.every(i => /ok/.test(i.cls)), JSON.stringify(items));
  const get = async to => { const [d] = await Promise.all([page.waitForEvent('download'), page.click('a.dl[download="' + to + '"]')]); return fs.readFileSync(await d.path()); };
  const x = await get('SANDERS_91.xml');
  check('PRLD to XML in the browser equals the Factory Door Pro XML', x.toString('utf8') === fs.readFileSync(path.join(FIX, 'SANDERS_91.xml'), 'utf8'), x.slice(0, 200));
  const p = await get('KOPPENWALLER_1880.prld');
  const back = await V.prldToXml(p);
  check('XML to PRLD in the browser turns back into the same XML', back.xml === fs.readFileSync(path.join(FIX, 'KOPPENWALLER_1880.xml'), 'utf8'), back.xml.slice(0, 200));
  const pr = await get('1-test-preset-SMITH-from-order.prld');
  const pb = await V.prldToXml(pr);
  check('preset XML makes a PRLD with its 3 doors', pb.doors === 3, pb.doors);
  check('door table lists the doors', /Door Type Style Handing Swing Measured/i.test(items.map(i => i.text).join(' ')), items[0].text);
  if (process.env.SHOTS) await page.screenshot({ path: path.join(process.env.SHOTS, 'prld-page.png'), fullPage: true });
  check('no page errors', !errs.length, errs.join(' | '));
  await b.close(); srv.close();
  console.log(fails ? fails + ' FAILED' : 'ALL PASS'); process.exit(fails ? 1 : 0);
})();
