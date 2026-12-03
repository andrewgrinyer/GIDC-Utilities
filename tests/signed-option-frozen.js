// Measurement app 2.84: a signed option is frozen. Andrew, 3 Dec: "when adding
// doors to a new option B an already signed option A's estimate might be
// changing as well". Doors added, removed or changed while working on another
// option must never change what the customer signed.
//
//   node tests/signed-option-frozen.js
//   (or PLAYWRIGHT=/path/to/playwright node tests/signed-option-frozen.js)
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
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 600)));
  if(!ok) fails++;
};

(async () => {
  await new Promise(ok => server.listen(0, ok));
  const url = 'http://127.0.0.1:' + server.address().port + '/';
  const browser = await chromium.launch();
  const page = await browser.newPage({viewport:{width:1280, height:900}});
  const errors = [];
  page.on('pageerror', e => errors.push(String(e)));
  await page.goto(url); await page.waitForTimeout(300);
  await page.evaluate(() => {
    state.me = {name:'admin', role:'admin'};
    const j = newJob(); Object.assign(j, {customer:'Frozen Test', address:'1 Main St', city:'Cambridge', phone:'519 555 0100', salesRep:'Andrew Grinyer',
      leadTime:'8-10 Weeks', docType:'Sales Contract - Cash Web Pricing'}); j.inHome = false; j.openings = [];
    window.addOp = (type, W, H, style) => {
      const op = newOpening(j.openings.length + 1, null, j);
      Object.assign(op, {location:'Room ' + (j.openings.length + 1), existingType:type, openW:String(W), openH:String(H), cond:'Jamb'});
      Object.assign(op.options[0].v, {doorType:type, productType:'1.375 Hollow', doorStyle:style || 'Kingston', install:'YES', paintColour:'STD White', handleType:'Passage'});
      applyQtyRule(op); j.openings.push(op); return op;
    };
    addOp('Single Swing', 30.25, 81); addOp('Single Swing', 28.25, 81);
    state.job = j; state.view = 'job'; render();
  });
  await page.click('[data-review]'); await page.waitForFunction(() => state.reviewReady, null, {timeout:30000});
  const look = () => page.evaluate(() => { calcJob(state.job); return {opt:activeOpt(state.job), total:cv('U54'), doors:state.job.openings.length,
    ok:signedOk(state.job), fp:signFp(state.job), bar:(document.querySelector('.qbar') || {}).textContent || ''}; });

  // Option A is signed
  const a0 = await page.evaluate(() => { const j = state.job; calcJob(j);
    j.signed = {at:new Date().toISOString(), name:'Jane', fp:signFp(j), opt:activeOpt(j), qrev:quoteRev(j), rev:0, marks:{}};
    markSigned(j); render(); return {total:cv('U54'), fp:signFp(j)}; });
  check('Option A signed with a total', typeof a0.total === 'number' && a0.total > 0, a0);

  // + Option B, and doors are added, changed and removed on B
  await page.click('[data-qnew]'); await page.waitForTimeout(200);
  await page.evaluate(() => { const j = state.job;
    addOp('Single Swing', 32.25, 81, 'Logan'); addOp('Single Swing', 24.25, 81, 'Logan');
    j.openings[0].options[0].v.doorStyle = 'Rosario'; calcJob(j); render(); });
  const b = await look();
  check('Option B has the added doors and a different total', b.opt === 'B' && b.doors === 4 && b.total !== a0.total, b);

  // back to Option A: exactly what was signed
  await page.click('[data-qopt="A"]'); await page.waitForTimeout(200);
  const a1 = await look();
  check('back on Option A the total is what was signed', a1.opt === 'A' && a1.total === a0.total, [a0, a1]);
  check('and it is still signed (signatures show)', a1.ok && a1.fp === a0.fp, [a0, a1]);
  const rv = await page.evaluate(() => reviewLines(state.job).length);

  // and Option B still has its doors
  await page.click('[data-qopt="B"]'); await page.waitForTimeout(200);
  const b2 = await look();
  check('Option B keeps its added doors and total', b2.opt === 'B' && b2.total === b.total, [b, b2]);

  // a door added on B with the real button gets the next number, never one A uses
  const nums = await page.evaluate(() => { state.view = 'job'; document.body.classList.remove('reviewing'); render();
    document.querySelector('[data-addop]').click(); return state.job.openings.map(o => o.number); });
  await page.waitForTimeout(150);
  check('a door added on B is number 5', JSON.stringify(nums) === '[1,2,3,4,5]', nums);

  // removing door 2 on B keeps it on signed A, with its number
  await page.evaluate(() => { const j = state.job; j.openings = j.openings.filter(o => o.number !== 5);
    state.view = 'job'; state.openOpening = j.openings[1].id; render(); });
  await page.evaluate(() => document.querySelector('[data-rmop="' + state.job.openings[1].id + '"]').click());
  await page.waitForTimeout(150); await page.click('#sure [data-sure="yes"]'); await page.waitForTimeout(150);
  const bn = await page.evaluate(() => state.job.openings.map(o => o.number));
  check('door 2 removed on B, the others keep their numbers', JSON.stringify(bn) === '[1,3,4]', bn);
  await page.evaluate(() => { state.view = 'review'; document.body.classList.add('reviewing'); render(); });
  await page.click('[data-qopt="A"]'); await page.waitForTimeout(200);
  const a2 = await look();
  const an = await page.evaluate(() => state.job.openings.map(o => o.number));
  check('Option A still has doors 1 and 2 as signed', JSON.stringify(an) === '[1,2]' && a2.total === a0.total && a2.ok, [an, a2]);
  await page.click('[data-qopt="B"]'); await page.waitForTimeout(200);
  const bn2 = await page.evaluate(() => state.job.openings.map(o => o.number));
  check('and Option B is still 1, 3 and 4', JSON.stringify(bn2) === '[1,3,4]', bn2);

  // a job already hit before 2.84: B's doors saved into A. Put back what was signed fixes it
  await page.evaluate(() => { const j = state.job, Q = ensureQuotes(j);
    j.openings.push(...Object.values(Q.parked || {})); delete Q.parked; j.openings.sort((a, b) => a.number - b.number);
    Q.opts.A.data = choicesOf(j); Q.opts.A.data.ops[j.openings[0].id].options[0].v.doorStyle = 'Rosario';
    switchOpt(j, 'A'); calcJob(j); render(); });
  const hit = await look();
  const btn = await page.locator('[data-signrestore]').count();
  check('an already changed Option A shows changed and a Put back button', !hit.ok && hit.total !== a0.total && btn === 1, [hit, btn]);
  await page.click('[data-signrestore]'); await page.waitForTimeout(150); await page.click('#sure [data-sure="yes"]'); await page.waitForTimeout(300);
  const fixed = await look();
  const fn = await page.evaluate(() => state.job.openings.map(o => o.number));
  check('Put back what was signed makes Option A exactly as signed', fixed.ok && fixed.total === a0.total && JSON.stringify(fn) === '[1,2]', [fixed, fn]);
  await page.click('[data-qopt="B"]'); await page.waitForTimeout(200);
  const b3 = await page.evaluate(() => state.job.openings.map(o => o.number));
  check('Option B still has its doors after the put back (door 2 was removed on B)', JSON.stringify(b3) === '[1,3,4]', b3);

  // removing Option B drops the doors only it had
  await page.click('[data-qopt="A"]'); await page.waitForTimeout(200);
  await page.click('[data-qrm="B"]'); await page.waitForTimeout(150); await page.click('#sure [data-sure="yes"]'); await page.waitForTimeout(150);
  const left = await page.evaluate(() => [state.job.openings.length, !!ensureQuotes(state.job).parked]);
  check('removing Option B drops the doors only B had', left[0] === 2 && !left[1], left);

  check('no page errors', !errors.length, errors);
  await browser.close(); server.close();
  console.log(fails ? fails + ' FAILED' : 'ALL PASSED');
  process.exit(fails ? 1 : 0);
})();
