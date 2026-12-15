// Quotation Utility 2.99.14: Option A never changes when Option B is worked on,
// signed or not. Andrew, 15 Dec: "the measurement app is modifying option A
// when making changes in option b for quoting". 2.84 froze only a signed A;
// an unsigned A still took every door added on B, with B's choices.
//
//   node tests/option-a-unchanged.js
//   (or PLAYWRIGHT=/path/to/playwright node tests/option-a-unchanged.js)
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
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok ? '' : '  got: ' + String(JSON.stringify(got)).slice(0, 600)));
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
    const j = newJob(); Object.assign(j, {customer:'Option Test', address:'1 Main St', city:'Cambridge', phone:'519 555 0100', salesRep:'Andrew Grinyer',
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
  const snap = () => page.evaluate(() => { const j = state.job; calcJob(j);
    return {opt:activeOpt(j), total:cv('U54'), nums:j.openings.map(o => o.number),
      choices:JSON.stringify(choicesOf(j)), sizes:JSON.stringify(j.openings.map(o => [o.number, o.openW, o.openH]))}; });

  // Option A is NOT signed; an estimate was made for it
  const a0 = await page.evaluate(() => { const j = state.job; calcJob(j); lockRev(j, 'estimate'); render();
    return {total:cv('U54')}; });
  const A0 = await snap();
  check("Option A unsigned with a total", typeof a0.total === "number" && a0.total > 0, A0);

  // + Option B: doors added, a style changed, a quantity changed, a door removed, materials and fees changed
  await page.click('[data-qnew]'); await page.waitForTimeout(200);
  await page.evaluate(() => { const j = state.job;
    addOp('Single Swing', 32.25, 81, 'Logan'); addOp('Single Swing', 24.25, 81, 'Logan');
    j.openings[0].options[0].v.doorStyle = 'Rosario'; j.openings[0].options[0].v.handleType = 'Privacy';
    j.materials[0] = {desc:'Extra trim', price:'120', qty:'1'}; calcJob(j); render(); });
  const B1 = await snap();
  check('Option B has 4 doors and its own total', B1.opt === 'B' && B1.nums.join() === '1,2,3,4' && B1.total !== A0.total, B1);

  await page.click('[data-qopt="A"]'); await page.waitForTimeout(200);
  const A1 = await snap();
  check('back on Option A: the same doors', A1.nums.join() === A0.nums.join(), [A0.nums, A1.nums]);
  check('back on Option A: the same choices', A1.choices === A0.choices, [A0.choices, A1.choices]);
  check('back on Option A: the same total', A1.total === A0.total, [A0.total, A1.total]);
  check('Option A estimate is still the same revision', await page.evaluate(() => quoteRev(state.job)) === 1);

  await page.click('[data-qopt="B"]'); await page.waitForTimeout(200);
  const B2 = await snap();
  check('Option B keeps its doors, choices and total', B2.nums.join() === B1.nums.join() && B2.choices === B1.choices && B2.total === B1.total, [B1, B2]);

  // a door removed on B stays on A with its number
  await page.evaluate(() => { const j = state.job; state.view = 'job'; document.body.classList.remove('reviewing'); state.openOpening = j.openings[1].id; render(); });
  await page.evaluate(() => document.querySelector('[data-rmop="' + state.job.openings[1].id + '"]').click());
  await page.waitForTimeout(150); await page.click('#sure [data-sure="yes"]'); await page.waitForTimeout(150);
  const bn = await page.evaluate(() => state.job.openings.map(o => o.number).join());
  check('door 2 removed on B, numbers unchanged', bn === '1,3,4', bn);
  // a door added with the real button on B is 5
  const n5 = await page.evaluate(() => { document.querySelector('[data-addop]').click(); return state.job.openings.map(o => o.number).join(); });
  check('a door added on B is number 5', n5 === '1,3,4,5', n5);
  await page.evaluate(() => { state.view = 'review'; document.body.classList.add('reviewing'); render(); });
  await page.click('[data-qopt="A"]'); await page.waitForTimeout(200);
  const A2 = await snap();
  check('Option A still exactly as before (doors 1 and 2, same total)', A2.nums.join() === '1,2' && A2.choices === A0.choices && A2.total === A0.total, [A0, A2]);

  // a door added on A does not appear on B; B can add it back from Removed openings
  const a3 = await page.evaluate(() => { const j = state.job; state.view = 'job'; document.body.classList.remove('reviewing'); render();
    document.querySelector('[data-addop]').click(); return j.openings.map(o => o.number).join(); });
  check('a door added on A is number 6', a3 === '1,2,6', a3);
  await page.evaluate(() => { state.view = 'review'; document.body.classList.add('reviewing'); render(); });
  await page.click('[data-qopt="B"]'); await page.waitForTimeout(200);
  const B3 = await snap();
  const offB = await page.evaluate(() => offThisOption(state.job).map(x => x.op.number).join());
  check('Option B is unchanged by the door added on A', B3.nums.join() === '1,3,4,5', B3.nums);
  check('B lists doors 2 and 6 under Removed openings to add back', offB === '2,6', offB);

  // a new option C starts as a copy of B, and A is still the same after it
  await page.click('[data-qnew]'); await page.waitForTimeout(200);
  const C = await snap();
  check('Option C starts as a copy of B', C.opt === 'C' && C.nums.join() === B3.nums.join() && C.total === B3.total, [B3, C]);
  await page.click('[data-qopt="A"]'); await page.waitForTimeout(200);
  const A4 = await snap();
  check('Option A still the same after Option C', A4.nums.join() === '1,2,6' && A4.total !== undefined, A4);

  // saved and opened again, nothing moves
  const rt = await page.evaluate(() => { const j = JSON.parse(JSON.stringify(state.job)); state.job = j; switchOpt(j, 'B');
    return j.openings.map(o => o.number).join(); });
  check('after a reload Option B is still 1, 3, 4, 5', rt === '1,3,4,5', rt);

  check('no page errors', !errors.length, errors);
  await browser.close(); server.close();
  console.log(fails ? fails + ' FAILED' : 'ALL PASSED');
  process.exit(fails ? 1 : 0);
})();
