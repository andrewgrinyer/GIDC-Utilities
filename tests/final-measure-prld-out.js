// Final Measure 1.27.2 (Andrew 18 Dec 2026): the Proliner file as a PRLD, for the
// newer Proliner on GIDC Options 5.0 that opens only PRLD. The PRLD the app saves
// must read back (with the converter) as the same doors the XML file carries, and a
// measured PRLD loads onto the doors like a measured XML does.
// Fake Supabase, nothing leaves the machine.
//
//   node tests/final-measure-prld-out.js      (SHOTS=dir saves pictures and files)
const { chromium, devices } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const PC = require('../tools-site/prld/prld-convert.js');
const DIR = path.join(__dirname, '..', 'final-measure');
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p);
  if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : p.endsWith('.png') ? 'image/png' : 'text/html'); r.end(fs.readFileSync(f));
}).listen(8744);
const form = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'sold-order-form.json'), 'utf8'));
const ORDER = {id:'m1', dealer_id:'G1', order_ref:'Mary Smith', customer_name:'GRINYER', status:'draft', customer_addr:'12 Elm St',
  customer_city:'Barrie', door_count:2, created_at:'2026-12-09T20:00:00Z', created_by_name:'Measurement app', form};
let fails = 0; const patches = [];
const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 700))); if(!ok) fails++; };
const doors = x => (x.match(/<Measurement Name="[^"]*">[\s\S]*?<\/Measurement>/g) || []).map(m => {
  const g = t => ((new RegExp('<' + t + '>([^<]*)</' + t + '>')).exec(m) || [])[1];
  return [/Name="([^"]*)"/.exec(m)[1], g('Style'), g('Handing'), g('Swing'), g('BlankDoorWxH_WxH') || g('BlankDoor')].join('|');
});
(async () => {
  // the three converter files in Final Measure are the tools site's, unchanged
  ['fflate.js', 'prld-codec.js', 'prld-templates.js', 'prld-convert.js'].forEach(f => check(f + ' same as tools-site/prld',
    fs.readFileSync(path.join(DIR, f), 'utf8') === fs.readFileSync(path.join(__dirname, '..', 'tools-site', 'prld', f), 'utf8'), f));
  const b = await chromium.launch();
  for(const noStreams of [false, true]){
  const T = noStreams ? '[no streams, older Safari] ' : '';
  const ctx = await b.newContext(Object.assign({}, devices['iPhone 13'], {acceptDownloads:true}));
  const page = await ctx.newPage();
  const errs = []; page.on('pageerror', e => errs.push(e.message));
  // 1.28.1, Andrew 19 Dec: his iPad's Safari has no CompressionStream / DecompressionStream; fflate.js steps in
  if(noStreams) await page.addInitScript(() => { delete window.CompressionStream; delete window.DecompressionStream; });
  await page.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const req = route.request(), u = new URL(req.url());
    const j = (x, s=200) => route.fulfill({status:s, contentType:'application/json', body:JSON.stringify(x)});
    if(u.pathname === '/rest/v1/profiles') return j([{name:'Kevin Tech', role:null, measure_tech:true}]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_orders') return j([JSON.parse(JSON.stringify(ORDER))]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_order') return j(JSON.parse(JSON.stringify(ORDER)));
    if(u.pathname === '/rest/v1/dealer_orders' && req.method() === 'PATCH'){ patches.push(JSON.parse(req.postData())); return j([Object.assign({}, ORDER)]); }
    return j([]);
  });
  await page.goto('http://localhost:8744/');
  await page.evaluate(() => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id:'u1'}})));
  await page.goto('http://localhost:8744/');
  await page.waitForSelector('[data-open="m1"]');
  await page.click('[data-open="m1"]');
  await page.waitForSelector('[data-plprld]');
  const shot = async n => { if(process.env.SHOTS) await page.screenshot({path:path.join(process.env.SHOTS, n), fullPage:true}); };
  check(T + 'PRLD button is ready', !(await page.$eval('[data-plprld]', e => e.disabled)), null);
  check(T + 'version 1.28.3 or later', /Final Measure 1\.(28\.3|29)/.test(await page.content()), null);
  for(const lib of ['gidc', 'stock']){
    await page.selectOption('#pl-lib', lib);
    const [dx] = await Promise.all([page.waitForEvent('download'), page.click('[data-plxml]')]);
    const xml = fs.readFileSync(await dx.path(), 'utf8');
    const [dp] = await Promise.all([page.waitForEvent('download'), page.click('[data-plprld]')]);
    const bytes = fs.readFileSync(await dp.path());
    if(process.env.SHOTS){ fs.writeFileSync(path.join(process.env.SHOTS, 'fm-' + lib + '.xml'), xml); fs.writeFileSync(path.join(process.env.SHOTS, 'fm-' + lib + '.prld'), bytes); }
    let back = null, err = null; try{ back = await PC.prldToXml(new Uint8Array(bytes)); }catch(e){ err = e.message; }
    check(T + lib + ': PRLD named like the XML (' + dp.suggestedFilename() + ')', dp.suggestedFilename() === dx.suggestedFilename().replace(/\.xml$/, '.prld'), dp.suggestedFilename());
    check(T + lib + ': PRLD reads back, same project and doors (number, room, handing, swing, blank) as the XML',
      back && back.name === (/<Project Name="([^"]*)"/.exec(xml) || [])[1] && doors(back.xml).join() === doors(xml).join() && doors(xml).length > 0,
      {err, x: doors(xml), p: back && doors(back.xml), name: back && back.name});
  }
  if(process.env.SHOTS) await page.locator('.card', {hasText: 'Load Measured Proliner File'}).screenshot({path: path.join(process.env.SHOTS, 'fm-prld-out-card.png')});
  // a measured PRLD comes back from the USB drive: KOPPENWALLER's measured door, numbered 3 like this order's swing
  const kx = fs.readFileSync(path.join(__dirname, 'fixtures', 'prld', 'KOPPENWALLER_1880.xml'), 'utf8').replace(/<Measurement Name="1">/, '<Measurement Name="3">');
  const blank = /<BlankDoorWxH_WxH>([^<]*)</.exec(kx)[1];
  const kp = Buffer.from(await PC.xmlToPrld(kx));
  await page.selectOption('#pl-lib', 'gidc');
  await page.setInputFiles('#pl-in', {name:'SMITH 12.prld', mimeType:'application/octet-stream', buffer:kp});
  await page.waitForFunction(() => /Loaded SMITH 12\.prld/.test(document.getElementById('app').innerText), null, {timeout: 8000}).catch(() => {});
  const jt = await page.innerText('#app');
  const m = /([\d.]+)\s*x\s*([\d.]+)/.exec(blank);
  check(T + 'measured PRLD loads: door 3 gets the blank ' + blank, /Loaded SMITH 12\.prld/.test(jt) && new RegExp('Door 3 ' + m[1] + 'x' + m[2]).test(jt), jt.slice(0, 900));
  await shot('fm-prld-out-loaded.png');
  check(T + 'no page errors', !errs.length, errs);
  if(noStreams) check(T + 'streams really gone', await page.evaluate(() => typeof CompressionStream === 'undefined' && typeof DecompressionStream === 'undefined'), null);
  await ctx.close();
  }
  await b.close(); srv.close(); process.exit(fails ? 1 : 0);
})();
