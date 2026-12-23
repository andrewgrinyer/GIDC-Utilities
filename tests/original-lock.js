// Measurement app 2.85: the original in home measurements are locked, and a
// removed opening is kept with Add back. Andrew, 3 Dec: "if the sales person
// deleted a door that door is gone for good, if the customer asks to have it
// added back we don't have the data". Door numbers never change.
//
//   node tests/original-lock.js   (SHOT=/path.png also saves a phone screenshot)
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
    state.me = {name:'Andrew Grinyer', role:'admin'};
    const j = newJob(); Object.assign(j, {customer:'Original Test', address:'1 Main St', city:'Cambridge', phone:'519 555 0100', salesRep:'Andrew Grinyer',
      leadTime:'8-10 Weeks', docType:'Sales Contract - Cash Web Pricing'}); j.inHome = false; j.openings = [];
    window.addOp = (type, W, H, style, loc) => {
      const op = newOpening(nextOpNumber(j), null, j);
      Object.assign(op, {location:loc || ('Room ' + (j.openings.length + 1)), existingType:type, openW:String(W), openH:String(H), cond:'Jamb'});
      Object.assign(op.options[0].v, {doorType:type, productType:'1.375 Hollow', doorStyle:style || 'Kingston', install:'YES', paintColour:'STD White', handleType:'Passage'});
      applyQtyRule(op); j.openings.push(op); return op;
    };
    addOp('Single Swing', 30.25, 81, 0, 'Master bedroom'); addOp('Single Swing', 28.25, 81, 0, 'Bathroom'); addOp('Bifold', 48.5, 81, 0, 'Hall closet');
    state.job = j; state.view = 'job'; render();
  });
  const nums = () => page.evaluate(() => state.job.openings.map(o => o.number));
  const yes = async () => { await page.waitForTimeout(150); await page.click('#sure [data-sure="yes"]'); await page.waitForTimeout(150); };

  check('an unlocked job shows the Lock button', await page.locator('[data-origlock]').count() === 1);
  await page.click('[data-origlock]'); await yes();
  const o1 = await page.evaluate(() => ({n:state.job.orig.ops.length, why:state.job.orig.why, by:state.job.orig.by, txt:document.querySelector('.origbox').textContent}));
  check('Lock saves all 3 openings as the original', o1.n === 3 && o1.why === 'button' && /locked/.test(o1.txt), o1);
  check('and the Lock button is gone', await page.locator('[data-origlock]').count() === 0);

  // the working copy changes, the original does not
  await page.evaluate(() => { state.job.openings[0].openW = '32.25'; render(); });
  const w = await page.evaluate(() => [state.job.openings[0].openW, state.job.orig.ops[0].openW]);
  check('changing a size on the job leaves the original as measured', w[0] === '32.25' && w[1] === '30.25', w);
  check('locking again does nothing', await page.evaluate(() => lockOriginal(state.job, 'estimate') === false && state.job.orig.why === 'button'));

  // remove door 2 with the real button: no renumbering, kept under Removed openings
  await page.evaluate(() => { state.openOpening = state.job.openings[1].id; render(); document.querySelector('[data-rmop="' + state.job.openings[1].id + '"]').click(); });
  await yes();
  check('door 2 removed, 1 and 3 keep their numbers', JSON.stringify(await nums()) === '[1,3]', await nums());
  const rm = await page.evaluate(() => (document.querySelector('.removedbox') || {}).textContent || '');
  check('Removed openings lists door 2 with Add back', /Bathroom/.test(rm) && /Add back/.test(rm), rm);
  await page.evaluate(() => document.querySelector('.removedbox [data-addback]').click()); await page.waitForTimeout(150);
  const back = await page.evaluate(() => { const o = state.job.openings[1]; return {nums:state.job.openings.map(x => x.number), loc:o.location, w:o.openW, gone:!document.querySelector('.removedbox')}; });
  check('Add back returns door 2 with its number and measurements', JSON.stringify(back.nums) === '[1,2,3]' && back.loc === 'Bathroom' && back.w === '28.25' && back.gone, back);

  // a new opening after the original
  await page.evaluate(() => document.querySelector('[data-addop]').click()); await page.waitForTimeout(150);
  const n4 = await page.evaluate(() => { const o = state.job.openings[3]; return {n:o.number, after:afterOrig(state.job, o), tag:!!document.querySelector('#op-' + o.id + ' .orig-new')}; });
  check('a new opening is 4 and marked added after original', n4.n === 4 && n4.after && n4.tag, n4);
  await page.evaluate(() => { state.openOpening = state.job.openings[3].id; render(); document.querySelector('[data-rmop="' + state.job.openings[3].id + '"]').click(); });
  await yes();
  await page.evaluate(() => document.querySelector('[data-addop]').click()); await page.waitForTimeout(150);
  check('after removing 4 the next new opening is 5, never 4 again', JSON.stringify(await nums()) === '[1,2,3,5]', await nums());

  // an opening lost before 2.85 comes back from the original
  await page.evaluate(() => { const j = state.job; j.openings = j.openings.filter(o => o.number !== 3); render(); });
  const lost = await page.evaluate(() => (document.querySelector('.removedbox') || {}).textContent || '');
  check('an opening only in the original shows under Removed openings', /Hall closet/.test(lost) && /original/.test(lost), lost);
  await page.evaluate(() => document.querySelector('.removedbox [data-addback="' + state.job.orig.ops[2].id + '"]').click()); await page.waitForTimeout(150);
  const hc = await page.evaluate(() => { const o = state.job.openings.find(x => x.number === 3); return o && [o.location, o.openW, o !== state.job.orig.ops[2]]; });
  check('and Add back brings it back as first measured (a copy, the original stays)', hc && hc[0] === 'Hall closet' && hc[1] === '48.5' && hc[2], hc);

  // View original
  await page.click('[data-origview]'); await page.waitForTimeout(100);
  const tab = await page.evaluate(() => [...document.querySelectorAll('.ob-tab tr')].map(r => r.textContent));
  check('View original lists the 3 original openings', tab.length === 4 && /30.25 x 81/.test(tab[1]), tab);
  await page.setViewportSize({width:390, height:844});
  await page.evaluate(() => { state.openOpening = null; const j = state.job; removeOpening(j, j.openings[1]); render(); window.scrollTo(0, document.querySelector('.origbox').offsetTop - 60); });
  await page.waitForTimeout(200);
  if(process.env.SHOT) await page.screenshot({path:process.env.SHOT, fullPage:true});
  await page.setViewportSize({width:1280, height:900});

  // options are subsets: removed on B, still on A
  await page.evaluate(() => { addBack(state.job, Object.values(state.job.removed).find(o => o.number === 2).id); render(); });
  await page.click('[data-review]'); await page.waitForFunction(() => state.reviewReady, null, {timeout:30000});
  await page.click('[data-qnew]'); await page.waitForTimeout(200);
  await page.evaluate(() => { state.view = 'job'; document.body.classList.remove('reviewing'); state.openOpening = state.job.openings[0].id; render();
    document.querySelector('[data-rmop="' + state.job.openings[0].id + '"]').click(); });
  await yes();
  const ob = await page.evaluate(() => ({opt:activeOpt(state.job), nums:state.job.openings.map(o => o.number), txt:(document.querySelector('.removedbox') || {}).textContent || ''}));
  check('door 1 removed on Option B shows as still on Option A', ob.opt === 'B' && JSON.stringify(ob.nums) === '[2,3,5]' && /still on Option A/.test(ob.txt), ob);
  await page.evaluate(() => { switchOpt(state.job, 'A'); render(); });
  check('Option A still has door 1', JSON.stringify(await nums()) === '[1,2,3,5]', await nums());
  await page.evaluate(() => { switchOpt(state.job, 'B'); render(); });
  check('Option B still without it', JSON.stringify(await nums()) === '[2,3,5]', await nums());
  await page.evaluate(() => document.querySelector('.removedbox [data-addback="' + Object.keys(state.job.qt.parked)[0] + '"]').click()); await page.waitForTimeout(150);
  check('Add back on B puts door 1 back on B', JSON.stringify(await nums()) === '[1,2,3,5]', await nums());

  // an estimate locks it
  const est = await page.evaluate(() => { const j = newJob(); j.openings[0].location = 'Den'; state.job = j; lockRev(j, 'estimate'); return j.orig && [j.orig.why, j.orig.ops.length]; });
  check('making an estimate locks the original', est && est[0] === 'estimate' && est[1] === 1, est);

  // 45 minutes idle locks it when the job is opened; 10 minutes does not
  const idle = await page.evaluate(async () => {
    const mk = async (mins, loc) => { const j = newJob(); j.customer = loc; j.openings[0].location = loc; await saveJob(j);
      j.updated = Date.now() - mins * 60000; await Local.set(jobKey(j.id), JSON.stringify(j)); return j.id; };
    const a = await mk(46, 'Idle'), b = await mk(10, 'Busy');
    state.job = null; state.view = 'jobs'; render();
    const open = async id => { document.querySelector('[data-open="' + id + '"]').click(); await new Promise(r => setTimeout(r, 300)); const j = state.job;
      state.job = null; state.view = 'jobs'; render(); return j; };
    const ja = await open(a), jb = await open(b);
    await new Promise(r => setTimeout(r, 300));
    const saved = JSON.parse(await Local.get(jobKey(a)));
    return {a:ja.orig && ja.orig.why, b:!!jb.orig, saved:saved.orig && saved.orig.why};
  });
  check('a job idle 46 minutes locks when opened, and is saved', idle.a === 'idle' && idle.saved === 'idle', idle);
  check('a job idle 10 minutes does not lock', idle.b === false, idle);
  check('the timer locks an open job once 45 minutes pass', await page.evaluate(() => { const j = newJob(); j.updated = Date.now() - 50 * 60000; state.job = j; return idleLock(j) && j.orig.why === 'idle'; }));

  check('no page errors', !errors.length, errors);
  await browser.close(); server.close();
  console.log(fails ? fails + ' FAILED' : 'ALL PASSED');
  process.exit(fails ? 1 : 0);
})();
