// Measurement app 2.99: a signed job keeps its contract lines for the dealer
// portal order (sql/sold-jobs-to-portal.sql makes the order from them when
// Access marks the job Sold). Checks the lines match the contract workbook
// cell for cell, keep the opening numbers, and stay as signed.
//
//   node tests/portal-lines.js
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
const check = (name, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 800))); if(!ok) fails++; };
(async () => {
  await new Promise(ok => server.listen(0, ok));
  const url = 'http://127.0.0.1:' + server.address().port + '/';
  const browser = await chromium.launch();
  const page = await browser.newPage({viewport:{width:1280, height:900}});
  const errors = []; page.on('pageerror', e => errors.push(String(e)));
  await page.goto(url); await page.waitForTimeout(300);
  const r = await page.evaluate(async () => {
    state.me = {name:'admin', role:'admin'};
    const j = newJob(); Object.assign(j, {customer:'Portal Test', address:'1 Main St', city:'Cambridge', phone:'519 555 0100', salesRep:'Andrew Grinyer',
      leadTime:'8-10 Weeks', docType:'Sales Contract - Cash Web Pricing'}); j.inHome = false; j.openings = [];
    const add = (n, type, W, H, extra) => { const op = newOpening(n, null, j);
      Object.assign(op, {location:'Room ' + n, existingType:type, openW:String(W), openH:String(H), cond:'Jamb'}, extra || {});
      Object.assign(op.options[0].v, {doorType:type, productType:'1.375 Hollow', doorStyle:'Kingston', install:'YES', paintColour:'Extra White', handleType:'Passage', hwColour:'Matte Black'});
      applyQtyRule(op); j.openings.push(op); return op; };
    add(1, 'Single Swing', 30.25, 81, {swingDir:'LI'}); add(4, 'Bifold', 47.5, 80.5); add(7, 'Bypass', 60, 81);
    state.job = j; state.view = 'job';
    const before = portalLines(j);
    // the contract cells for the same lines
    const cells = {}; sheetInputs(j).forEach(([ref, v]) => cells[ref] = v);
    const unsigned = (keepPortalLines(j), j.portalLines);
    j.signed = {at:new Date().toISOString(), name:'Jane', fp:signFp(j), opt:activeOpt(j), qrev:quoteRev(j), rev:0, marks:{}};
    keepPortalLines(j); const signed = JSON.parse(JSON.stringify(j.portalLines));
    // a change after signing: the signature no longer matches, the kept lines stay
    j.openings[0].openW = '32.25'; keepPortalLines(j);
    return {before, cells, unsigned, signed, after: j.portalLines};
  });
  const L = r.before;
  check('one line per door, opening numbers kept (1, 4, 7)', L.map(x => x.opening).join() === '1,4,7', L.map(x => x.opening));
  const rows = [9, 10, 11];
  const same = L.every((x, i) => { const c = k => r.cells[k + rows[i]];
    return c('B') === x.location && c('C') === x.qty && c('E') === x.doorType && c('F') === x.doorStyle && c('D') === x.productType &&
           c('J') === x.height && c('L') === x.width && c('K') === x.reRail && c('Q') === x.paintColour && c('V') === x.install &&
           c('N') === x.handleType && c('P') === x.hwColour; });
  check('lines match the contract workbook cells exactly', same, {L, cells: rows.map(n => ['B','C','D','E','F','J','K','L','Q','V','N','P'].map(k => r.cells[k + n]))});
  check('Opening Width is the measured opening (30.25, 47.5, 60)', L.map(x => x.width).join() === '30.25,47.5,60', L.map(x => x.width));
  check('swing direction and slab come along', L[0].swing === 'LI' && L[0].slabW > 0 && L[0].openW === '30.25', L[0]);
  check('nothing kept before the job is signed', !r.unsigned, r.unsigned);
  check('kept once signed', r.signed && r.signed.lines.length === 3 && r.signed.opt, r.signed);
  check('a change after signing leaves the signed lines alone', r.after.lines[0].openW === '30.25' && r.after.at === r.signed.at, r.after.lines[0]);
  check('no page errors', !errors.length, errors);
  await browser.close(); server.close();
  process.exit(fails ? 1 : 0);
})();
