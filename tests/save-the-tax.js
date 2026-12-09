// Measurement app 2.93/2.94: only Sales Contract document types, and the Save the Tax promo (Andrew, 9 Dec).
// Save the Tax prices as Web Pricing; 2.94: a Save the Tax discount (subtotal x 13/113), HST on the lower price, total = subtotal.
//
//   node tests/save-the-tax.js
//   (or PLAYWRIGHT=/path/to/playwright node tests/save-the-tax.js)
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

  const lists = await page.evaluate(() => ({types:LISTS.docType, fresh:newJob().docType}));
  check('no Estimate document types left', lists.types.length === 7 && lists.types.every(t => /^Sales Contract - /.test(t)), lists.types);
  check('Save the Tax Cash and Credit are there, no Financing one', lists.types.indexOf('Sales Contract - Cash Save the Tax') !== -1 &&
    lists.types.indexOf('Sales Contract - Credit Save the Tax') !== -1 && !lists.types.some(t => /Financing Save/.test(t)), lists.types);
  check('a new job starts as Sales Contract Financing', lists.fresh === 'Sales Contract - Financing', lists.fresh);

  const sw = await page.evaluate(() => {
    const a = {docType:'Estimate - Cash BOGO'}, b = {docType:'Estimate - Financing', signed:{at:'2026-12-01'}}, c = {docType:'Sales Contract - Credit BOGO'};
    return [contractType(a), a.docType, contractType(b), b.docType, contractType(c), c.docType];
  });
  check('an unsigned Estimate job becomes the matching Sales Contract type', sw[0] === true && sw[1] === 'Sales Contract - Cash BOGO', sw);
  check('a signed job keeps what was signed', sw[2] === false && sw[3] === 'Estimate - Financing', sw);
  check('a Sales Contract job is left alone', sw[4] === false && sw[5] === 'Sales Contract - Credit BOGO', sw);

  await page.evaluate(() => {
    state.me = {name:'admin', role:'admin'};
    const j = newJob(); Object.assign(j, {customer:'Tax Test', address:'1 Main St', city:'Cambridge', phone:'519 555 0100', salesRep:'Andrew Grinyer',
      leadTime:'8-10 Weeks', docType:'Sales Contract - Cash Web Pricing'}); j.inHome = false; j.openings = [];
    const add = (type, W, H) => {
      const op = newOpening(j.openings.length + 1, null, j);
      Object.assign(op, {location:'Foyer 1', existingType:type, openW:String(W), openH:String(H), cond:'Jamb'});
      Object.assign(op.options[0].v, {doorType:type, productType:'1.375 Hollow', doorStyle:'Kingston', install:'YES', paintColour:'STD White', handleType:'Passage'});
      applyQtyRule(op); j.openings.push(op); return op;
    };
    add('Single Swing', 30.25, 81); add('Single Swing', 28.25, 81);
    state.job = j; state.view = 'job'; render();
  });
  await page.click('[data-review]'); await page.waitForFunction(() => state.reviewReady, null, {timeout:30000});
  const T = t => page.evaluate(t => { state.job.docType = t; calcJob(state.job);
    const n = r => Math.round(cv(r) * 100) / 100; return {door:n('T9'), sub:n('U51'), tax:n('U52'), fee:n('U53'), grand:n('U54'), dep:n('U56'), note:totalNote(state.job)}; }, t);
  const cw = await T('Sales Contract - Cash Web Pricing'), cs = await T('Sales Contract - Cash Save the Tax');
  const kw = await T('Sales Contract - Credit Web Pricing'), ks = await T('Sales Contract - Credit Save the Tax');
  const fin = await T('Sales Contract - Financing'), cb = await T('Sales Contract - Cash BOGO');
  console.log(JSON.stringify({cw, cs, kw, ks, fin, cb}));
  check('Cash Web Pricing is subtotal plus tax, no card fee', cw.sub > 0 && cw.fee === 0 && Math.abs(cw.grand - (cw.sub + cw.tax)) < 0.01, cw);
  check('Save the Tax prices doors as Web Pricing', cs.door === cw.door && cs.sub === cw.sub && ks.door === kw.door, {cs, cw, ks, kw});
  check('Cash Save the Tax: HST is 13% of the price after the discount, total is the subtotal',
    cs.tax === Math.round(cs.sub * 13 / 113 * 100) / 100 && Math.abs((cs.sub - cs.tax) * 0.13 - cs.tax) < 0.01 && cs.fee === 0 && cs.grand === cs.sub, cs);
  check('deposit is 50% of the new total', Math.abs(cs.dep - cs.grand / 2) < 0.01, cs);
  check('Credit Save the Tax: card fee on the subtotal, tax not added', ks.fee > 0 && Math.abs(ks.grand - (ks.sub + ks.fee)) < 0.01 &&
    Math.abs(ks.fee - kw.fee * ks.sub / (kw.sub + kw.tax)) < 0.02, {ks, kw});
  check('the note gives the discount, price, HST and the tax saved', cs.note === 'Save the Tax: discount $' + cs.tax.toFixed(2) + ', price $' + (cs.sub - cs.tax).toLocaleString('en-CA', {minimumFractionDigits:2}) +
    ' plus HST $' + cs.tax.toFixed(2) + '. You save $' + cw.tax.toFixed(2) + ' in sales tax.' && cw.note.indexOf('Save the Tax') === -1, [cs.note, cw.note]);
  check('Financing and BOGO are untouched', fin.grand === Math.round((fin.sub + fin.tax + fin.fee) * 100) / 100 && cb.grand > 0 && cb.door !== cw.door, {fin, cb});

  // the minus discount combines with it
  const disc = await page.evaluate(() => { state.job.docType = 'Sales Contract - Cash Save the Tax'; state.job.materials[0] = {desc:'Discount', price:'-100', qty:'1'};
    calcJob(state.job); const n = r => Math.round(cv(r) * 100) / 100; return {sub:n('U51'), grand:n('U54')}; });
  check('a minus discount lowers the Save the Tax total', Math.abs(disc.grand - (cs.sub - 100)) < 0.01 && disc.grand === disc.sub, {disc, cs});
  await page.evaluate(() => { state.job.materials[0] = {desc:'', price:'', qty:''}; calcJob(state.job); render(); });
  await page.waitForTimeout(300);
  const scr = await page.evaluate(() => { const box = [...document.querySelectorAll('.rv-box')].find(b => /Order Total/.test(b.textContent));
    return {rows:[...box.querySelectorAll('tr')].map(tr => [...tr.children].map(td => td.textContent.trim()).join('|')), strike:document.querySelectorAll('s').length,
      hint:[...document.querySelectorAll('.hint')].map(x => x.textContent).find(t => /Save the Tax/.test(t)) || ''}; });
  const at = scr.rows.findIndex(r => /^Sub Total\|/.test(r));
  check('the review screen shows the Save the Tax discount under the Sub Total', at >= 0 && scr.rows[at + 1] === 'Save the Tax discount|-$' + cs.tax.toFixed(2) &&
    scr.rows[at + 2] === 'Sales Tax|$' + cs.tax.toFixed(2) && scr.strike === 0, scr.rows);
  check('and the Save the Tax note under the totals', /You save/.test(scr.hint), scr);
  if(process.env.SHOTS){ await page.locator('.rv-sum').scrollIntoViewIfNeeded(); await page.locator('.rv-sum').screenshot({path:path.join(process.env.SHOTS, 'save-the-tax-review.png')}); }

  // the workbook: formulas know Save the Tax, U52 crossed out
  if(process.env.SHOTS) await page.evaluate(() => { window.SHOTS_XLSX = 1; });
  const wb = await page.evaluate(async () => {
    const { unzipSync, zipSync, strToU8, strFromU8 } = getZipLib();
    const zip = unzipSync(templateBytes());
    const key = 'xl/worksheets/sheet3.xml';
    zip[key] = strToU8(fillSheet(strFromU8(zip[key]), state.job));
    const ws = strFromU8(zip[key]), st = strFromU8(zip['xl/styles.xml']);
    const f = ref => { const m = ws.match(new RegExp('<c r="' + ref + '"[^>]*><f>([^<]*)</f>')); return m ? m[1] : ''; };
    const xb = window.SHOTS_XLSX ? Array.from(zipSync(zip, {level:6})) : null;
    return {xb, u52:f('U52'), u54:f('U54'), u53:f('U53'), s9:f('S9'), q59:f('Q59'), cf:/<conditionalFormatting sqref="U52">/.test(ws), dxf:/<dxf><font><strike\/><\/font><\/dxf><\/dxfs>/.test(st),
      dxfs:(st.match(/<dxfs count="(\d+)"/) || [])[1], again:fillSheet(fillSheet(strFromU8(unzipSync(templateBytes())[key]), state.job), state.job).split('Cash Save the Tax').length};
  });
  if(process.env.SHOTS && wb.xb) fs.writeFileSync(path.join(process.env.SHOTS, 'save-the-tax.xlsx'), Buffer.from(wb.xb));
  check('workbook Grand Total leaves the tax out on Save the Tax', /Save the Tax/.test(wb.u54) && /U51\+U53/.test(wb.u54), wb.u54);
  check('workbook door price treats Save the Tax as Web Pricing', /Cash Save the Tax/.test(wb.s9) && /Credit Save the Tax/.test(wb.s9), wb.s9.slice(0, 400));
  check('workbook HST on the price after the discount', /ROUND\(U51\*13\/113,2\)/.test(wb.u52), wb.u52);
  check('workbook card fee on the subtotal for Credit Save the Tax', /Credit Save the Tax(&quot;|"),U51\*/.test(wb.u53), wb.u53);
  check('workbook note gives the discount', /Save the Tax: discount/.test(wb.q59), wb.q59);
  check('nothing crossed out in the workbook any more', !wb.cf && wb.dxfs === '1', wb);
  check('patching twice does not add it twice', wb.again > 1 && wb.again < 200, wb.again);

  // contract PDF builds
  const pdfOk = await page.evaluate(async () => { const b = await contractPdf(state.job, {}); return b && b.length > 1000; });
  check('the contract PDF builds with Save the Tax', pdfOk, pdfOk);
  const pdfRows = await page.evaluate(() => sumBoxes(state.job).find(b => b.price).rows.map(r => boxText({}, {c:'Q'}, r, 0) + '|' + boxText({}, {c:'U', money:true}, r, 1)));
  check('the contract totals box has the discount line', pdfRows.indexOf('Save the Tax discount|-$' + cs.tax.toFixed(2)) === pdfRows.findIndex(r => /^Sub Total/.test(r)) + 1, pdfRows);
  const qOk = await page.evaluate(async () => { const Q = quoteFigures(state.job); const b = await contractPdf(state.job, {quote:true, blank:true});
    return {sums:Q.sums.map(s => s.label + '|' + s.amount), grand:Q.grand, ok:b && b.length > 1000}; });
  check('the estimate summary shows the discount and the HST, and builds', qOk.ok && qOk.grand === cs.sub && qOk.sums[1] === 'Save the Tax discount|-' + cs.tax &&
    qOk.sums[2] === 'HST (ON) 13%|' + cs.tax, qOk);
  if(process.env.SHOTS){ const b = await page.evaluate(async () => Array.from(await contractPdf(state.job, {}))); fs.writeFileSync(path.join(process.env.SHOTS, 'save-the-tax-contract.pdf'), Buffer.from(b));
    const q = await page.evaluate(async () => Array.from(await contractPdf(state.job, {quote:true, blank:true}))); fs.writeFileSync(path.join(process.env.SHOTS, 'save-the-tax-estimate.pdf'), Buffer.from(q)); }
  check('no script errors', errors.length === 0, errors);
  await browser.close(); server.close();
  console.log(fails ? fails + ' FAILED' : 'ALL PASS'); process.exit(fails ? 1 : 0);
})();
