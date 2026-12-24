// Quotation Utility 2.99.30 (Andrew 24 Dec): a swing door in a rough opening
// must be at least 1 1/2" narrower (whole door) and 1 1/2" shorter than the
// rough opening, at the stock size ordered; 4" or more over = bigger door
// recommended. Same limits as the installer jamb drawing.
//
//   node tests/rough-door-fit.js            (SHOT=dir also saves screenshots)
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
const check = (name, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 900))); if(!ok) fails++; };
(async () => {
  await new Promise(ok => server.listen(0, ok));
  const url = 'http://127.0.0.1:' + server.address().port + '/';
  const browser = await chromium.launch();
  const page = await browser.newPage({viewport:{width:1280, height:900}});
  const errors = []; page.on('pageerror', e => errors.push(String(e)));
  await page.goto(url); await page.waitForTimeout(300);
  const r = await page.evaluate(() => {
    state.me = {name:'admin', role:'admin'};
    const j = newJob(); Object.assign(j, {customer:'Rough Test', address:'1 Main St', city:'Cambridge', phone:'519 555 0100', salesRep:'Andrew Grinyer',
      leadTime:'8-10 Weeks'}); j.inHome = false; j.openings = [];
    const add = (n, type, W, H, cond, style) => { const op = newOpening(n, null, j);
      Object.assign(op, {location:'Room ' + n, existingType:type, openW:String(W), openH:String(H), cond:cond || 'Rough Opening', jambW:'4.625', swingDir:'LI'});
      Object.assign(op.options[0].v, {doorType:type, productType:'1.375 Hollow', doorStyle:style || 'Kingston', install:'YES', paintColour:'Extra White', handleType:'Passage', hwColour:'Matte Black'});
      applyQtyRule(op); j.openings.push(op); return op; };
    const ok1 = add(1, 'Single Swing', 33.5, 83.5);        // 30 x 80, 3 1/2 each way
    const dbl = add(2, 'Double Swing Dummy', 69.5, 82);    // 2 x 32 = 64, 5 1/2 over
    const tall = add(3, 'Single Swing', 33.5, 85);         // 80 high, 5 over
    const cut = add(4, 'Single Swing', 33.5, 81);          // 80 cut to 79 1/2
    const bif = add(5, 'Bifold', 50, 86);                  // not a swing door
    const jam = add(6, 'Single Swing', 34, 86, 'Jamb');    // not a rough opening
    const wide = add(7, 'Single Swing', 41, 83.5);         // 36 is the widest
    state.job = j;
    const W = op => roughWarnings(op).map(x => (x.stop ? 'STOP ' : '') + x.t);
    const out = {ok1:W(ok1), dbl:W(dbl), tall:W(tall), cut:W(cut), bif:W(bif), jam:W(jam), wide:W(wide),
      fitDbl:roughFit(dbl, dbl.options[0]), fitCut:roughFit(cut, cut.options[0]), blockedBefore:!!roughTooBig(j)};
    // a door that breaks the rule (none can be picked today, so force one)
    const keep = openPlan;
    openPlan = (op, o) => { const P = keep(op, o); if(P && op === ok1){ P.blankW = 33; P.blankH = 82.25; } return P; };
    out.big = W(ok1); out.blocked = roughTooBig(j) && roughTooBig(j).number; cut.openH = '83.5';
    j.signed = {at:new Date().toISOString(), name:'Jane', fp:signFp(j), opt:activeOpt(j), qrev:quoteRev(j), rev:0, marks:{}};
    out.blockedSigned = !!roughTooBig(j);
    delete j.signed;
    openPlan = keep;
    return out;
  });
  check('30 x 80 in a 33 1/2 x 83 1/2 rough opening: nothing to say', r.ok1.length === 0, r.ok1);
  check('double: whole width judged (64 in 69 1/2), 5 1/2 over', r.fitDbl.doorW === 64 && r.fitDbl.gapW === 5.5, r.fitDbl);
  check('double: two 34s recommended (68 leaves 1 1/2)', r.dbl.length === 1 && /Recommend A Bigger Door/.test(r.dbl[0]) && /2 doors at 2'10" \(34"\) each/.test(r.dbl[0]), r.dbl);
  check('85 high: no stock door fits, special order up to 83 1/2', r.tall.length === 1 && /special order up to 83 1\/2" high/.test(r.tall[0]), r.tall);
  check('81 high: the 80 ordered is judged as ordered, so it stops', r.cut.length === 1 && /^STOP /.test(r.cut[0]) && /only 1" shorter/.test(r.cut[0]) && /up to 32" x 79 1\/2"/.test(r.cut[0]) && r.fitCut.doorH === 80, {w:r.cut, f:r.fitCut});
  check('bifold in a rough opening: not checked', r.bif.length === 0, r.bif);
  check('existing jamb: not checked', r.jam.length === 0, r.jam);
  check('41 wide: special order up to 39 1/2', r.wide.length === 1 && /special order a door up to 39 1\/2" wide/.test(r.wide[0]), r.wide);
  check('the 81 high opening stops the review', r.blockedBefore === true, r.blockedBefore);
  check('a door too big: red stop naming both ways', r.big.length && /^STOP Door Too Big For The Rough Opening/.test(r.big[0]) && /only 1\/2" narrower/.test(r.big[0]) && /only 1 1\/4" shorter/.test(r.big[0]), r.big);
  check('a door too big stops the review on opening 1', r.blocked === 1, r.blocked);
  check('a signed job is never stopped', !r.blockedSigned, r.blockedSigned);
  if(process.env.SHOT){
    await page.evaluate(() => { const j = state.job; state.view = 'job'; state.openOpening = j.openings[1].id; render(); });
    await page.waitForTimeout(300);
    const el = await page.$('[data-opid="' + await page.evaluate(() => state.job.openings[1].id) + '"]');
    await page.screenshot({path: path.join(process.env.SHOT, 'job.png'), fullPage: true});
  }
  check('no page errors', !errors.length, errors);
  await browser.close(); server.close();
  process.exit(fails ? 1 : 0);
})();
