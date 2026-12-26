// Quotation Utility 2.99.28: an optional photo permission tick box on the
// "Sign the order" step, just above the signature (Andrew 23 Dec). It starts
// unticked, never stops the signing, and the answer is saved with the
// signature (job.signed.photos). Already signed jobs are not changed.
//
//   node tests/photo-permission.js      (SHOT=/tmp/pp.png for pictures)

const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'measurement-app');
const TYPES = {'.js':'text/javascript', '.png':'image/png', '.jpg':'image/jpeg', '.pdf':'application/pdf'};
const server = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p);
  if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  let body = fs.readFileSync(f);
  if(p === '/index.html') body = body.toString('utf8')
    .replace("supabaseUrl: 'https://baakegbtuygtldksmant.supabase.co'", "supabaseUrl: ''");
  r.setHeader('Content-Type', TYPES[path.extname(p)] || 'text/html');
  r.end(body);
});
const reviewed = async p => { if(await p.locator('#sure .reviewed').count()){ await p.click('#sure .reviewed'); await p.waitForTimeout(200); } };
let fails = 0;
const check = (name, ok, got) => {
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok ? '' : '  got: ' + String(JSON.stringify(got)).slice(0, 400)));
  if(!ok) fails++;
};

(async () => {
  await new Promise(ok => server.listen(0, ok));
  const url = 'http://127.0.0.1:' + server.address().port + '/';
  const browser = await chromium.launch();
  const page = await browser.newPage({viewport:{width:1180, height:820}, deviceScaleFactor:process.env.SHOT ? 2 : 1});
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  await page.goto(url); await page.waitForTimeout(300);
  const setup = () => page.evaluate(() => {
    state.me = {name:'tester', role:'admin'};
    const j = newJob(); Object.assign(j, {customer:'Jane Sample', address:'12 Main St', city:'Cambridge',
      phone:'519 555 1234', email:'jane@example.com', salesRep:'Sam Rep', leadTime:'8-10 Weeks',
      docType:'Sales Contract - Cash Web Pricing'}); j.inHome = false; j.openings = [];
    const op = newOpening(1, null, j);
    Object.assign(op, {location:'Hall', existingType:'Single Swing', openW:'30.25', openH:'81', cond:'Jamb'});
    Object.assign(op.options[0].v, {doorType:'Single Swing', productType:'1.375 Hollow', doorStyle:'Kingston',
      install:'YES', paintColour:'STD White', handleType:'Passage'});
    applyQtyRule(op); j.openings.push(op);
    state.job = j; state.view = 'job'; render();
  });
  const review = async () => { await page.click('[data-review]');
    await page.waitForFunction(() => state.reviewReady, null, {timeout:30000}); await page.waitForTimeout(200); };
  const ink = async () => { const c = await page.$('.signpad canvas'); const b = await c.boundingBox();
    await page.mouse.move(b.x + b.width * .2, b.y + b.height * .6); await page.mouse.down();
    for(let i = 1; i <= 12; i++) await page.mouse.move(b.x + b.width * (.2 + i * .05), b.y + b.height * (.6 - .25 * Math.sin(i / 2)));
    await page.mouse.up(); };
  // sign every step; tick (true/false) on the order step; snap = take pictures
  const signAll = async (tick, snap) => {
    await page.click('[data-sign]'); await page.waitForTimeout(200); await reviewed(page);
    await page.click('[data-sp="start"]'); await page.waitForTimeout(200);
    const n = await page.evaluate(() => signFields(state.job).length);
    const seen = [];
    for(let k = 0; k < n; k++){
      const box = await page.$('#sp-photos');
      seen.push(!!box);
      if(box){
        check('the photo tick starts unticked', !(await box.isChecked()));
        if(snap){ await page.waitForSelector('.sp-spot.on', {timeout:20000}).catch(() => {}); await page.waitForTimeout(300);
          await page.screenshot({path:snap.replace('.png', '-1-unticked.png')}); }
        if(tick) await box.check();
      }
      if(await page.$('.signpad canvas')) await ink();
      if(box && snap){ await page.waitForTimeout(150); await page.screenshot({path:snap.replace('.png', '-2-ticked.png')}); }
      await page.click('[data-sp="next"]'); await page.waitForTimeout(60);
    }
    await page.waitForTimeout(2500);
    return seen;
  };

  // 1. signed WITHOUT ticking: signing goes through, answer saved as No
  await setup(); await review();
  const seen = await signAll(false);
  check('the tick shows on one step only (the order signature)', seen.filter(Boolean).length === 1 && seen[0], seen);
  const a = await page.evaluate(() => ({ok:signedOk(state.job), photos:state.job.signed.photos,
    banner:(document.querySelector('.rv-signed') || {}).innerText || ''}));
  check('not ticked: still signed', a.ok, a);
  check('not ticked: saved as No', a.photos === false, a);
  check('the review says Photos: No', /Photos: No/.test(a.banner), a);

  // 2. ticked: saved as Yes
  await setup(); await review();
  await signAll(true, process.env.SHOT);
  const b = await page.evaluate(() => ({ok:signedOk(state.job), photos:state.job.signed.photos,
    banner:(document.querySelector('.rv-signed') || {}).innerText || ''}));
  check('ticked: signed and saved as Yes', b.ok && b.photos === true, b);
  check('the review says Photos: Yes', /Photos: Yes, may be used/.test(b.banner), b);
  if(process.env.SHOT){ const el = await page.$('.rv-signed'); if(el) await el.screenshot({path:process.env.SHOT.replace('.png', '-3-review.png')}); }

  // 3. a job signed before 2.99.28 (no answer) is unchanged: still signed, nothing added
  const c = await page.evaluate(() => { delete state.job.signed.photos; render();
    return {ok:signedOk(state.job), banner:(document.querySelector('.rv-signed') || {}).innerText || ''}; });
  check('an older signed job stays signed and shows no photo line', c.ok && !/Photos/.test(c.banner), c);

  // 4. the photo answer does not touch the signature fingerprint
  const fp = await page.evaluate(() => { const f1 = signFp(state.job); state.job.signed.photos = true; return f1 === signFp(state.job); });
  check('the photo answer is not part of what was signed', fp);

  check('no page errors', errors.length === 0, errors);
  await browser.close(); server.close();
  console.log(fails ? fails + ' FAILED' : 'ALL PASSED');
  process.exit(fails ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
