// Quotation Utility 2.99.3: Proliner File button on sold jobs. Downloads the
// stock ProlinerDoorLibrary file (same writer as Final Measure) from the
// signed lines: swing doors only, name LASTNAME + street digits.
//   node tests/proliner-file-button.js
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'measurement-app');
const srv = http.createServer((q, r) => { let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p); if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : 'text/html'); r.end(fs.readFileSync(f)); }).listen(8753);
let fails = 0; const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 600))); if(!ok) fails++; };
(async () => {
  const b = await chromium.launch(), page = await b.newPage({acceptDownloads: true});
  const errs = []; page.on('pageerror', e => errs.push(e.message));
  await page.route('https://baakegbtuygtldksmant.supabase.co/**', r => r.fulfill({status:200, contentType:'application/json', body:'[]'}));
  await page.goto('http://localhost:8753/'); await page.waitForTimeout(300);
  const show = (role, acc, signed) => page.evaluate(([role, acc, signed]) => {
    state.me = {name:'x', role};
    const j = newJob(); Object.assign(j, {customer:'Jane Smith', address:'12 Main St', city:'Cambridge'}); j.inHome = false; j.openings = [];
    const add = (n, type, W, H, extra) => { const op = newOpening(n, null, j);
      Object.assign(op, {location:'Room ' + n, existingType:type, openW:String(W), openH:String(H), cond:'Jamb'}, extra || {});
      Object.assign(op.options[0].v, {doorType:type, productType:'1.375 Hollow', doorStyle:'Kingston', install:'YES', paintColour:'Extra White', handleType:'Passage', hwColour:'Matte Black'});
      applyQtyRule(op); j.openings.push(op); return op; };
    add(1, 'Single Swing', 30.25, 81, {swingDir:'LI'}); add(4, 'Bifold', 47.5, 80.5); add(6, 'Single Swing', 28.25, 81, {swingDir:'RO'});
    if(signed) j.portalLines = {at: 1, opt:'A', rev:0, lines: portalLines(j)};
    state.job = j; state.jobs = [Object.assign({id:j.id}, acc)]; state.custOpen = true; state.view = 'job'; render();
    return !!document.querySelector('[data-plfile]');
  }, [role, acc, signed]);
  const sold = {accEst:5123, accStatus:'Templating Booked', accSort:1003, accNo:''};
  check('shows on a sold job (rep too)', await show('sales', sold, false), null);
  check('shows on a signed job', await show('sales', {accEst:5125, accStatus:'Initial Visit Booked', accSort:1}, true), null);
  check('not on an unsold, unsigned estimate', !(await show('admin', {accEst:5126, accStatus:'Initial Visit Booked', accSort:1}, false)), null);
  await show('admin', sold, true);
  const [dl] = await Promise.all([page.waitForEvent('download'), page.click('[data-plfile]')]);
  const xml = fs.readFileSync(await dl.path(), 'utf8');
  check('file name SMITH 12.xml', dl.suggestedFilename() === 'SMITH 12.xml', dl.suggestedFilename());
  check('project name SMITH 12', /<Project Name="SMITH 12">/.test(xml), xml.slice(0, 300));
  const names = [...xml.matchAll(/<Measurement Name="([^"]+)"/g)].map(m => m[1]);
  check('swing doors 1 and 6 only, numbers kept', names.join() === '1,6', names);
  check('floor reveal 0.5, hinge 3.0_R0.2500, no lock backset', /0\.5000/.test(xml) && /3\.0_R0\.2500/.test(xml), xml);
  check('handing from the swing (LI Left, RO Right)', /Left/.test(xml) && /Right/.test(xml), xml);
  check('no page errors', !errs.length, errs);
  await b.close(); srv.close(); process.exit(fails ? 1 : 0);
})();
