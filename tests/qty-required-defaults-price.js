// Quotation Utility 2.99.15 (Andrew 18 Dec 2026):
//  1. Review order will not open while a quoted opening has no quantity.
//  2. Select defaults, Apply to every door on the review reprices at once
//     (before, the price only moved after a door was switched away and back).
//  3. Override door count on a GDL set offers real counts only
//     (bypass 2, 3, 4; bifold 1 or 2, Andrew's answer); past the price list still 1 to 8.
//
//   node tests/qty-required-defaults-price.js
//   (or PLAYWRIGHT=/path/to/playwright node tests/qty-required-defaults-price.js)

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
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 500)));
  if(!ok) fails++;
};

(async () => {
  await new Promise(ok => server.listen(0, ok));
  const url = 'http://127.0.0.1:' + server.address().port + '/';
  const browser = await chromium.launch();
  const page = await browser.newPage({viewport:{width:1280, height:900}});
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  await page.goto(url); await page.waitForTimeout(300);

  // a swing (quantity set by its type) and a bypass with no quantity picked
  const ids = await page.evaluate(() => {
    state.me = {name:'admin', role:'admin'};
    const j = newJob(); j.customer = 'Qty Test'; j.inHome = false;
    const v = {productType:'1.375 Hollow', doorStyle:'Kingston', handleType:'Passage', install:'YES', paintColour:'STD White'};
    const op = j.openings[0];
    Object.assign(op, {location:'Bed 1', existingType:'Single Swing', cond:'Jamb', jambW:'4 5/8', swingDir:'Left', openW:'30', openH:'80.5'});
    Object.assign(op.options[0].v, v, {doorType:'Single Swing'}); applyQtyRule(op);
    const op2 = newOpening(2, null, j);
    Object.assign(op2, {location:'Bed 2 Clst', existingType:'Bypass', cond:'Jamb', openW:'60', openH:'80.5', qty:''});
    Object.assign(op2.options[0].v, v, {doorType:'Bypass', handleType:'Finger Pull Round'}); applyQtyRule(op2);
    j.openings.push(op2);
    state.job = j; state.view = 'job'; state.openOpening = null; render();
    return [op.id, op2.id];
  });
  await page.click('[data-review]'); await page.waitForTimeout(400);
  const blocked = await page.evaluate(() => ({view:state.view, open:state.openOpening,
    toast:(document.querySelector('#toast') || {}).textContent || ''}));
  check('Review order refused while the bypass has no quantity', blocked.view === 'job' && blocked.open === ids[1] &&
        /Opening 2: enter the quantity/.test(blocked.toast), blocked);

  await page.click('[data-pickqty="2"][data-op="' + ids[1] + '"]'); await page.waitForTimeout(200);
  await page.click('[data-review]');
  await page.waitForFunction(() => state.reviewReady && state.view === 'review', null, {timeout:15000});
  await page.waitForTimeout(200);
  check('with the quantity picked, the review opens', await page.evaluate(() => state.view) === 'review', null);

  // Select defaults with a door style priced differently, applied to every door
  const before = await page.evaluate(() => [cv('R' + PAGE_ROWS[0]), cv('R' + PAGE_ROWS[1])]);
  const style = await page.evaluate(b => {
    const job = state.job, keep = job.openings.map(op => op.options[0].v.doorStyle);
    for(const x of LISTS.doorStyle){
      const s = x && (x.n || x);
      if(typeof s !== 'string' || /GDL|Glissade|Economy|Custom/i.test(s) || s === keep[0]) continue;
      job.openings.forEach(op => { op.options[0].v.doorStyle = s; });
      calcJob(job);
      const r = cv('R' + PAGE_ROWS[0]);
      if(typeof r === 'number' && r > 0 && Math.abs(r - b[0]) > 5){
        job.openings.forEach((op, i) => { op.options[0].v.doorStyle = keep[i]; }); calcJob(job); render();
        return s;
      }
    }
    job.openings.forEach((op, i) => { op.options[0].v.doorStyle = keep[i]; }); calcJob(job); render();
    return null;
  }, before);
  check('found a door style with another price', !!style, style);
  await page.evaluate(s => { state.job.defaults = {doorStyle:s}; state.rvDefaults = true; render(); }, style);
  await page.click('[data-rvapplydef]'); await page.waitForTimeout(150);
  await page.click('[data-sure="yes"]'); await page.waitForTimeout(300);
  const after = await page.evaluate(() => ({r:[cv('R' + PAGE_ROWS[0]), cv('R' + PAGE_ROWS[1])],
    styles:state.job.openings.map(op => op.options[0].v.doorStyle)}));
  const fresh = await page.evaluate(() => { calcJob(state.job); return [cv('R' + PAGE_ROWS[0]), cv('R' + PAGE_ROWS[1])]; });
  check('Apply to every door set the style', after.styles.every(x => x === style), after);
  check('the price moved straight away, no switching back and forth', after.r[0] !== before[0] &&
        after.r[0] === fresh[0] && after.r[1] === fresh[1], {before, after:after.r, fresh});

  // GDL override counts
  const gdl = await page.evaluate(() => {
    const j = newJob(); const op = j.openings[0];
    Object.assign(op, {openW:'58.25', openH:'80', qty:2, qtyOverride:true});
    op.options[0].include = true; op.options[0].v.productType = 'GDL'; op.options[0].v.doorType = 'GDL ByPass'; op.options[0].v.doorStyle = 'Glissade Square';
    const by = isGdl(op.options[0]) ? qtyRule(op).choices.join() : 'not gdl';
    op.options[0].v.doorType = 'GDL BiFold';
    const bi = qtyRule(op).choices.join();
    op.options[0].v.doorType = 'GDL ByPass'; op.openW = '250';
    const past = qtyRule(op).choices.join();
    return {by, bi, past};
  });
  check('override on a GDL bypass offers 2, 3, 4', gdl.by === '2,3,4', gdl);
  check('override on a GDL bifold offers 1, 2', gdl.bi === '1,2', gdl);
  check('past the price list it is still 1 to 8', gdl.past === '1,2,3,4,5,6,7,8', gdl);

  check('no page errors', !errors.length, errors);
  await browser.close(); server.close();
  console.log(fails ? fails + ' FAILED' : 'ALL PASSED');
  process.exit(fails ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
