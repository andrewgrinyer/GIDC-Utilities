// Quotation Utility 2.99.3: Status Card tick, HST 5% instead of 13% (Andrew, 10 Dec). SHOTS=dir also writes samples.
// Ontario point of sale relief: the 8% Ontario part of the HST is not charged, the 5% federal part is.
//
//   node tests/status-card.js
//   (or PLAYWRIGHT=/path/to/playwright node tests/status-card.js)
//
// Prints PASS or FAIL per check and exits 1 on any failure.

const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'measurement-app');

const server = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p);
  if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  let body = fs.readFileSync(f);
  if(p === '/index.html') body = body.toString('utf8')
    .replace("supabaseUrl: 'https://baakegbtuygtldksmant.supabase.co'", "supabaseUrl: ''");
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : p.endsWith('.pdf') ? 'application/pdf' :
    p.endsWith('.png') ? 'image/png' : p.endsWith('.jpg') ? 'image/jpeg' : 'text/html');
  r.end(body);
});

let fails = 0;
const check = (name, ok, got) => {
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 500)));
  if(!ok) fails++;
};


(async () => {
  await new Promise(ok => server.listen(0, ok));
  const url = 'http://127.0.0.1:' + server.address().port + '/';
  const browser = await chromium.launch();
  const page = await browser.newPage({viewport:{width:1280, height:900}, acceptDownloads:true});
  const errors = []; page.on('pageerror', e => errors.push(String(e)));
  await page.goto(url); await page.waitForTimeout(300);
  await page.evaluate(() => {
    state.me = {name:'admin', role:'admin'};
    const j = newJob(); Object.assign(j, {customer:'Sample Customer', address:'12 Maple Ave', city:'Brantford', phone:'519 555 0100', salesRep:'Andrew Grinyer',
      leadTime:'8-10 Weeks', docType:'Sales Contract - Cash Web Pricing'}); j.inHome = false; j.openings = [];
    const add = (loc, type, W, H) => {
      const op = newOpening(j.openings.length + 1, null, j);
      Object.assign(op, {location:loc, existingType:type, openW:String(W), openH:String(H), cond:'Jamb'});
      Object.assign(op.options[0].v, {doorType:type, productType:'1.375 Hollow', doorStyle:'Kingston', install:'YES', paintColour:'STD White', handleType:'Passage'});
      applyQtyRule(op); j.openings.push(op); return op;
    };
    add('Master Bed', 'Single Swing', 30.25, 81); add('Bed 1', 'Single Swing', 28.25, 81); add('Bed 1 Clst', 'Bifold', 48, 81);
    state.job = j; state.view = 'job'; render();
  });
  await page.click('[data-review]'); await page.waitForFunction(() => state.reviewReady, null, {timeout:30000});
  const T = (t, sc) => page.evaluate(([t, sc]) => { state.job.docType = t; state.job.statusCard = sc ? {on:true, reg:'1234567890', band:'Six Nations', photo:'data:image/jpeg;base64,AA'} : {on:false};
    calcJob(state.job); const n = r => Math.round(cv(r) * 100) / 100;
    return {sub:n('U51'), tax:n('U52'), fee:n('U53'), grand:n('U54'), dep:n('U56'), note:totalNote(state.job)}; }, [t, sc]);
  const cw = await T('Sales Contract - Cash Web Pricing'), sw = await T('Sales Contract - Cash Web Pricing', 1);
  const cs = await T('Sales Contract - Cash Save the Tax'), ss = await T('Sales Contract - Cash Save the Tax', 1);
  const kw = await T('Sales Contract - Credit Web Pricing'), kws = await T('Sales Contract - Credit Web Pricing', 1);
  const fin = await T('Sales Contract - Financing'), fins = await T('Sales Contract - Financing', 1);
  const back = await T('Sales Contract - Cash Web Pricing');
  console.log(JSON.stringify({cw, sw, cs, ss, kw, kws, fin, fins}));
  const S = cw.sub, money0 = v => '$' + v.toLocaleString('en-CA', {minimumFractionDigits:2, maximumFractionDigits:2});
  check('ticked: HST is 5% of the subtotal, not 13%', sw.sub === S && sw.tax === Math.round(S * 5) / 100 && Math.abs(sw.grand - (S + sw.tax)) < 0.011, {sw, S});
  check('unticked: back to 13%', back.tax === cw.tax && back.grand === cw.grand && cw.tax === Math.round(S * 13) / 100, {back, cw});
  check('Credit: card fee on the lower total', kws.fee > 0 && kws.fee < kw.fee && Math.abs(kws.grand - (kws.sub + kws.tax + kws.fee)) < 0.011, {kw, kws});
  check('Financing: 5% too', Math.abs(fins.tax - fins.sub * 0.05) < 0.011 && fins.sub === fin.sub, {fin, fins});
  const D = Math.round(S * 13 / 113 * 100) / 100, P = Math.round((S - D) * 100) / 100;
  check('Save the Tax with a status card: discount 13/113 as usual (Andrew), HST 5% on the lower price', ss.sub === P && ss.tax === Math.round(P * 5) / 100 &&
    Math.abs(ss.grand - (P + ss.tax)) < 0.011, {ss, S, D, P});
  check('and You Save is the original total less the final price', /you save \$/.test(ss.note) &&
    ss.note.indexOf(money0(Math.round((S + Math.round(S * 5) / 100 - ss.grand) * 100) / 100)) !== -1, ss.note);
  check('the note gives the card number', /Registration No\. 1234567890, Band Six Nations/.test(sw.note) && !/Status Card/.test(cw.note), [sw.note, cw.note]);

  // the review screen
  await page.evaluate(() => { state.job.docType = 'Sales Contract - Cash Web Pricing'; state.job.statusCard = {on:false}; calcJob(state.job); render(); });
  check('the review has an unticked Status Card box', await page.evaluate(() => { const b = document.querySelector('[data-sctick]'); return !!b && !b.checked; }), null);
  await page.check('[data-sctick]'); await page.waitForTimeout(200);
  const ui = await page.evaluate(() => ({on:scOn(state.job), tax:Math.round(cv('U52') * 100) / 100, reg:!!document.querySelector('[data-scf="reg"]'), cam:!!document.querySelector('[data-scphoto]'),
    miss:missing(state.job).filter(m => /Status Card/.test(m)), rows:[...[...document.querySelectorAll('.rv-box')].find(b => /Order Total/.test(b.textContent)).querySelectorAll('tr')].map(tr => tr.textContent.trim())}));
  check('ticking it: 5%, asks for the number and the card photo', ui.on && ui.tax === sw.tax && ui.reg && ui.cam && ui.miss.length === 2, ui);
  check('the totals say HST 5% (Status Card)', ui.rows.some(r => /^Sales Tax 5% \(Status Card\)/.test(r)), ui.rows);
  const fp0 = await page.evaluate(() => signFp(state.job));
  await page.fill('[data-scf="reg"]', '1234567890'); await page.dispatchEvent('[data-scf="reg"]', 'change');
  await page.fill('[data-scf="band"]', 'Six Nations'); await page.dispatchEvent('[data-scf="band"]', 'change');
  // a made up card photo
  const png = await page.evaluate(() => { const c = document.createElement('canvas'); c.width = 856; c.height = 540; const x = c.getContext('2d');
    x.fillStyle = '#e8eef5'; x.fillRect(0, 0, 856, 540); x.fillStyle = '#123'; x.font = 'bold 40px sans-serif'; x.fillText('SAMPLE CARD', 60, 120); x.font = '28px sans-serif'; x.fillText('Registration 1234567890', 60, 200);
    return c.toDataURL('image/png').split(',')[1]; });
  await page.setInputFiles('[data-scphoto]', {name:'card.png', mimeType:'image/png', buffer:Buffer.from(png, 'base64')});
  await page.waitForFunction(() => state.job.statusCard && state.job.statusCard.photo, null, {timeout:10000});
  const ui2 = await page.evaluate(() => ({miss:missing(state.job).filter(m => /Status Card/.test(m)), img:!!document.querySelector('.sc-ph img'), jpg:/^data:image\/jpeg/.test(state.job.statusCard.photo),
    kb:Math.round(state.job.statusCard.photo.length * 0.75 / 1024)}));
  check('with the number and photo nothing is missing; photo kept as a small JPEG', ui2.miss.length === 0 && ui2.img && ui2.jpg && ui2.kb < 400, ui2);
  check('the tick changes the contract fingerprint (signed contracts need signing again)', fp0 !== await page.evaluate(() => { const c = state.job.statusCard; const s = c.on; c.on = false; const f = signFp(state.job); c.on = s; return f; }), fp0);
  if(process.env.SHOTS){ await page.locator('.scard').scrollIntoViewIfNeeded(); await page.screenshot({path:path.join(process.env.SHOTS, 'review-tick.png'), clip:await page.locator('.scard').boundingBox().then(b => ({x:0, y:Math.max(0, b.y - 140), width:1280, height:b.height + 160}))});
    await page.locator('.rv-sum').scrollIntoViewIfNeeded(); await page.locator('.rv-sum').screenshot({path:path.join(process.env.SHOTS, 'review-totals.png')}); }

  // the workbook: only U52 changes, to 5%
  const wbOf = () => page.evaluate(() => { const { unzipSync, strFromU8 } = getZipLib(); const key = 'xl/worksheets/sheet3.xml';
    const raw = strFromU8(unzipSync(templateBytes())[key]), ws = fillSheet(raw, state.job), sc = state.job.statusCard.on; state.job.statusCard.on = false;
    const ws0 = fillSheet(raw, state.job); state.job.statusCard.on = sc;
    const cells = x => { const o = {}; x.replace(/<c r="([A-Z]+\d+)"[^>]*?(?:\/>|>.*?<\/c>)/g, (m, r) => { o[r] = m; return m; }); return o; };
    const a = cells(ws), b = cells(ws0); return {diff:Object.keys(a).filter(k => a[k] !== b[k]).concat(Object.keys(b).filter(k => !(k in a))), u52:a.U52, u51:a.U51, n:[Object.keys(a).length, Object.keys(b).length]}; });
  const wb = await wbOf();
  check('workbook (Web Pricing): only the Sales Tax cell differs, U51*0.05, no cells added', JSON.stringify(wb.diff) === '["U52"]' && /U51\*0\.05/.test(wb.u52) && wb.n[0] === wb.n[1], wb);
  await page.evaluate(() => { state.job.docType = 'Sales Contract - Cash Save the Tax'; calcJob(state.job); });
  const wb2 = await wbOf();
  check('workbook (Save the Tax): only U52 differs, U51 keeps 13/113', JSON.stringify(wb2.diff) === '["U52"]' && /13\/113/.test(wb2.u51), wb2);
  const q = await page.evaluate(() => quoteFigures(state.job).sums.map(s => s.label + '|' + s.amount));
  check('estimate (Save the Tax) says HST 5% on the status card', q.some(x => /^HST 5% \(Status Card, Ontario 8% Removed\)\|/.test(x)) && q.some(x => /^New HST 5%/.test(x)), q);
  if(process.env.SHOTS){
    for(const [t, n] of [['Sales Contract - Cash Web Pricing', 'web-pricing'], ['Sales Contract - Cash Save the Tax', 'save-the-tax']]){
      await page.evaluate(t => { state.job.docType = t; calcJob(state.job); }, t);
      const c = await page.evaluate(async () => Array.from(await contractPdf(state.job, {}))); fs.writeFileSync(path.join(process.env.SHOTS, 'contract-' + n + '.pdf'), Buffer.from(c));
      const e = await page.evaluate(async () => Array.from(await contractPdf(state.job, {quote:true, blank:true}))); fs.writeFileSync(path.join(process.env.SHOTS, 'estimate-' + n + '.pdf'), Buffer.from(e));
    }
  }
  check('no script errors', errors.length === 0, errors);
  await browser.close(); server.close();
  console.log(fails ? fails + ' FAILED' : 'ALL PASS'); process.exit(fails ? 1 : 0);
})();
