// Quotation Utility 2.99.17 (Andrew 18 Dec 2026): bifold width check from
// Andrew's sheet "GIDC Bifold Sizes by Brand and Style". Andrew's six tests,
// plus: Premium Bifold checked too, GDL and swing untouched, N/A price.
//
//   node tests/bifold-width-check.js   (SHOT=path.png saves the review)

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
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : 'text/html');
  r.end(body);
});

let fails = 0;
const check = (name, ok, got) => {
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 600)));
  if(!ok) fails++;
};

// [label, style, product, type, opening width, opening height, qty]
const CASES = [
  ['Masonite Lincoln Park 80 x 28', 'Lincoln Park', '1.375 Hollow', 'Bifold', '28.5', '80.5', 1],
  ['Masonite 2 Panel Roman 96 x 24', '2 Panel Roman Smooth', '1.375 Hollow', 'Bifold', '24.5', '96.5', 1],
  ['Lynden Whitman 80 x 30', 'Whitman', '1.375 Hollow', 'Bifold', '30.5', '80.5', 1],
  ['Lynden Whitman 84 x 30', 'Whitman', '1.375 Hollow', 'Bifold', '30.5', '84.5', 1],
  ['Trimlite 8401 primed 80 x 60', '1 Panel True Shaker', '1.375 Solid', 'Bifold', '60.5', '80.5', 2],
  ['Jeld Wen Birkdale 96 x 30', 'Birkdale Smooth', '1.375 Hollow', 'Bifold', '30.5', '96.5', 1],
  ['Premium Bifold Lincoln Park 80 x 28', 'Lincoln Park', '1.375 Hollow', 'Premium Bifold', '28.5', '81.5', 1],
  ['Lynden Benton 84 x 30 (no 84 row)', 'Benton', '1.375 Hollow', 'Bifold', '30.5', '84.5', 1],
  ['Lynden Whitman 80 x 28 (was between sizes)', 'Whitman', '1.375 Hollow', 'Bifold', '28.5', '80.5', 1],
  ['Swing Lincoln Park 28 (unchanged)', 'Lincoln Park', '1.375 Hollow', 'Single Swing', '28.25', '80.5', 1],
];

(async () => {
  await new Promise(ok => server.listen(0, ok));
  const url = 'http://127.0.0.1:' + server.address().port + '/';
  const browser = await chromium.launch();
  const page = await browser.newPage({viewport:{width:1400, height:900}});
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  await page.goto(url); await page.waitForTimeout(300);

  await page.evaluate(CASES => {
    state.me = {name:'admin', role:'admin'};
    const j = newJob(); j.customer = 'Bifold Test'; j.inHome = false; j.openings = [];
    CASES.forEach((c, i) => {
      const op = newOpening(i + 1, null, j);
      Object.assign(op, {location:'Bed ' + (i + 1) + ' Clst', existingType:c[3], cond:'Jamb', jambW:'4 5/8', swingDir:'Left',
        openW:c[4], openH:c[5], qty:c[6]});
      Object.assign(op.options[0].v, {productType:c[2], doorStyle:c[1], doorType:c[3],
        handleType:/Bifold/.test(c[3]) ? 'Bifold Knob' : 'Passage', install:'YES', paintColour:'STD White'});
      applyQtyRule(op); j.openings.push(op);
    });
    syncPlans(j);
    state.job = j; state.view = 'job'; state.openOpening = null; render();
  }, CASES);
  await page.click('[data-review]');
  await page.waitForFunction(() => state.reviewReady && state.view === 'review', null, {timeout:20000});
  await page.waitForTimeout(300);

  const got = await page.evaluate(() => state.job.openings.map((op, i) => {
    const o = op.options[0], z = sizeCheck(op, o, cv('R' + PAGE_ROWS[i])), ls = lineSize(op, o);
    return {word:sizeWord(z), status:z.status, na:!!z.na, stock:z.stock, why:z.why, price:cv('R' + PAGE_ROWS[i]),
      exportW:ls.width, exportH:ls.height};
  }));
  got.forEach((g, i) => console.log('  ' + CASES[i][0] + ': ' + g.word + ', ' + g.stock + ', price ' + g.price +
    ', workbook ' + g.exportW + ' x ' + g.exportH + (g.why.length ? '. ' + g.why.join('. ') : '')));

  const [lp, roman, w80, w84, tri, birk, prem, benton, w28, swing] = got;
  check('Lincoln Park 80 x 28: red flag, not available, price N/A', lp.status === 'so' && lp.na && lp.price === 'N/A' &&
    lp.why[0] === 'This style does not come in this bifold width (28")' && /comes in 24, 30, 36, 48, 60, 72 at 80"/.test(lp.why[1]), lp);
  check('2 Panel Roman 96 x 24: red flag, offers 30, 32, 36, 60, 72', roman.na &&
    /comes in 30, 32, 36, 60, 72 at 96"/.test(roman.why[1]), roman);
  check('Whitman 80 x 30: Stock, priced', w80.status === 'ok' && w80.stock === '30" x 80"' && typeof w80.price === 'number' && w80.price > 0, w80);
  check('Whitman 84 x 30: Special Order', w84.status === 'so' && !w84.na && w84.why[0] === 'Bifold size is longer lead or special order' && w84.price === 'S/O', w84);
  check('Trimlite 8401 primed 80 x 60: Stock as two 30 units', tri.status === 'ok' && tri.stock === '60" x 80" (two 30" units)' &&
    tri.exportW === 60, tri);
  check('Birkdale 96 x 30: Check', birk.status === 'check' && birk.why[0] === 'Confirm this bifold size with the supplier', birk);
  check('Premium Bifold gets the same check', prem.na && prem.stock === '28" x 80"', prem);
  check('a height with no row: Check, height not listed', benton.status === 'check' && benton.why[0] === 'Bifold height not listed for this style', benton);
  check('Whitman 28 is now ordered at 28 and is Stock', w28.status === 'ok' && w28.exportW === 28, w28);
  check('a swing door is untouched', !swing.na && swing.word !== 'Not available' && !/bifold/i.test(swing.why.join(' ')), swing);
  const html = await page.evaluate(() => document.body.innerText);
  check('review shows Not available and the N/A note', /Not available/.test(html) && /N\/A means not available/.test(html), null);
  const so = await page.evaluate(() => specialOrders(state.job).map(x => x.n));
  check('not available doors are not listed as special orders on the contract', so.indexOf(1) < 0 && so.indexOf(4) >= 0, so);
  // 2.99.18, Andrew 18 Dec: a rough opening bifold 58 1/4 x 100 said "96 x 56"
  const rough = await page.evaluate(() => [['58.25', '100'], ['58.25', '82']].map(([W, H]) => {
    const j = newJob(), op = j.openings[0];
    Object.assign(op, {existingType:'Bifold', cond:'Rough Opening', openW:W, openH:H, qty:2});
    Object.assign(op.options[0].v, {productType:'1.375 Hollow', doorStyle:'Whitman', doorType:'Bifold'});
    op.options[0].include = true; applyQtyRule(op);
    const P = openPlan(op, op.options[0]), z = sizeCheck(op, op.options[0]), ls = lineSize(op, op.options[0]);
    return {so:P.so || '', blankW:P.blankW, exportW:ls.width, status:z.status, why:z.why.join(' ')};
  }));
  check('rough 58 1/4 x 100 bifold: too tall, special order, no 96 door', !!rough[0].so && /tall enough/.test(rough[0].why) &&
    rough[0].status === 'so' && rough[0].exportW === '', rough[0]);
  check('rough 58 1/4 x 82 bifold: two 30s, 60 on the workbook', rough[1].blankW === 30 && rough[1].exportW === 60, rough[1]);
  if(process.env.SHOT) await page.screenshot({path:process.env.SHOT, fullPage:true});
  check('no page errors', errors.length === 0, errors);
  await browser.close(); server.close();
  console.log(fails ? fails + ' FAILED' : 'ALL PASS');
  process.exit(fails ? 1 : 0);
})();
