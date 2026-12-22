// Quotation Utility 2.99.16: the x beside a door number on the review moves a
// one door opening to Removed openings, as Remove opening does. Before, it
// deleted the opening and renumbered the doors after it (Andrew 18 Dec:
// "yes no deleting"). Door numbers never change.
//
//   node tests/review-remove-keeps-numbers.js
//   (or PLAYWRIGHT=/path/to/playwright node tests/review-remove-keeps-numbers.js)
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
    const j = newJob(); Object.assign(j, {customer:'Remove Test', address:'1 Main St', city:'Cambridge', salesRep:'Andrew Grinyer',
      leadTime:'8-10 Weeks', docType:'Sales Contract - Cash Web Pricing'}); j.inHome = false; j.openings = [];
    [30.25, 28.25, 32.25].forEach((W, i) => {
      const op = newOpening(j.openings.length + 1, null, j);
      Object.assign(op, {location:'Room ' + (i + 1), existingType:'Single Swing', openW:String(W), openH:'81', cond:'Jamb'});
      Object.assign(op.options[0].v, {doorType:'Single Swing', productType:'1.375 Solid', doorStyle:'Kingston', install:'YES', paintColour:'STD White', handleType:'Passage'});
      applyQtyRule(op); j.openings.push(op); });
    state.job = j; state.view = 'job'; render();
  });
  await page.click('[data-review]'); await page.waitForFunction(() => state.reviewReady, null, {timeout:30000});
  const id2 = await page.evaluate(() => state.job.openings[1].id);
  await page.click('[data-revrm][data-op="' + id2 + '"]'); await page.waitForTimeout(150);
  const askText = await page.evaluate(() => document.querySelector('#sure').innerText);
  check('the question says it moves to Removed openings', /Removed openings/.test(askText) && !/move up a number/.test(askText), askText);
  await page.click('[data-sure="yes"]'); await page.waitForTimeout(300);
  const after = await page.evaluate(() => ({nums:state.job.openings.map(o => String(o.number)),
    removed:Object.values(state.job.removed || {}).map(o => [String(o.number), o.openW, o.location]),
    lines:reviewLines(state.job).length}));
  check('doors 1 and 3 keep their numbers', after.nums.join() === '1,3', after);
  check('door 2 is kept under Removed openings with its measurements', after.removed.length === 1 && after.removed[0][0] === '2' &&
    after.removed[0][1] === '28.25' && after.removed[0][2] === 'Room 2', after);
  check('the review prices 2 doors', after.lines === 2, after);
  await page.evaluate(id => { const op = addBack(state.job, id); calcJob(state.job); render(); return op && op.number; }, id2);
  const back = await page.evaluate(() => state.job.openings.map(o => String(o.number)).join());
  check('Add back returns door 2 as number 2', back === '1,2,3', back);
  check('no page errors', !errors.length, errors);
  await browser.close(); server.close();
  process.exit(fails ? 1 : 0);
})();
