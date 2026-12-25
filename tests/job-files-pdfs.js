// Quotation Utility 2.99.31 (Andrew 25 Dec 2026): the job PDFs for the customer folders.
// Makes the Initial Measurement and an estimate revision through jfWants() on a made up job,
// the same way the background filer does, and checks the keys and titles.
//   node tests/job-files-pdfs.js [outdir]
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'measurement-app');
const OUT = process.argv[2] || '/tmp';
const server = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p);
  if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  let body = fs.readFileSync(f);
  if(p === '/index.html') body = body.toString('utf8').replace("supabaseUrl: 'https://baakegbtuygtldksmant.supabase.co'", "supabaseUrl: ''");
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : p.endsWith('.png') ? 'image/png' : p.endsWith('.jpg') ? 'image/jpeg' : 'text/html');
  r.end(body);
});
const fail = m => { console.log('FAIL ' + m); process.exitCode = 1; };
(async () => {
  await new Promise(ok => server.listen(0, ok));
  const url = 'http://127.0.0.1:' + server.address().port + '/';
  const browser = await chromium.launch();
  const page = await browser.newPage({viewport:{width:1280, height:900}});
  const errors = []; page.on('pageerror', e => errors.push(String(e)));
  await page.goto(url); await page.waitForTimeout(300);
  await page.evaluate(() => {
    state.me = {name:'admin', role:'admin'};
    const j = newJob(); Object.assign(j, {customer:'Jane Sample', address:'12 Main St', city:'Cambridge', phone:'519 555 0100',
      email:'jane@example.com', salesRep:'Andrew Grinyer', leadTime:'8-10 Weeks', docType:'Sales Contract - Cash Web Pricing'});
    j.inHome = true; j.openings = [];
    const add = (loc, type, W, H, style, ht, hs, col, extra) => {
      const op = newOpening(j.openings.length + 1, null, j);
      Object.assign(op, {location:loc, existingType:type, openW:String(W), openH:String(H), cond:'Jamb'}, extra || {});
      Object.assign(op.options[0].v, {doorType:type, productType:'1.375 Hollow', doorStyle:style, install:'YES', paintColour:'Pure White',
        handleType:ht, handleStyle:hs, hwColour:col});
      applyQtyRule(op); j.openings.push(op); return op;
    };
    add('Main Bedroom', 'Single Swing', 32.125, 82, 'Bonneville', 'Passage', 'R - Latitude Collins', 'Satin Nickel', {cond:'Rough Opening', jambW:'4.625', swingDir:'LI', note:'Hardwood Floor'});
    add('Foyer Closet', 'Bifold', 48.25, 80.5, 'Bonneville', 'Bifold Knob', 'N/A', 'Satin Nickel', {existingType:'Bypass', note:'Old Track To Be Removed'});
    add('Main Bedroom Closet', 'Bypass', 72.5, 89.75, 'Bonneville', 'Finger Pull Round', 'N/A', 'Satin Nickel', {qty:2});
    state.job = j; state.view = 'job'; render();
  });
  await page.click('[data-review]');
  try{ await page.waitForFunction(() => state.reviewReady, null, {timeout:30000}); }
  catch(e){ console.log('review did not open:', await page.evaluate(() => (document.querySelector('#toast') || {}).textContent + ' / ' + JSON.stringify(missing(state.job)).slice(0, 400))); throw e; }
  const res = await page.evaluate(async () => {
    const job = state.job;
    lockRev(job, 'estimate', {to:'jane@example.com'});          // what Send Estimate does
    const saved = JSON.parse(JSON.stringify(job));
    const wants = jfWants(saved, false);
    const out = {keys:wants.map(w => w.key + ' | ' + w.title + ' | ' + w.folder), files:{}};
    for(const w of wants){
      const copy = JSON.parse(JSON.stringify(saved));
      const b = await w.make(copy);
      if(state.job && calc.job !== state.job) calcJob(state.job);
      out.files[w.key] = Array.from(b);
    }
    out.saved = saved;
    out.screenTotal = cv('U54'); out.calcIsScreen = calc.job === state.job;
    out.backfillKeys = jfWants({openings:[], closets:[]}, true).length;
    return out;
  });
  fs.writeFileSync(path.join(OUT, 'job-files-sample-job.json'), JSON.stringify(res.saved));
  console.log(res.keys.join('\n'));
  if(!res.keys.some(k => k.startsWith('initial | Initial Measurement | quote'))) fail('no initial measurement');
  if(!res.keys.some(k => k.startsWith('estimate:A:1 | Estimate Rev 1 | quote'))) fail('no estimate A rev 1');
  if(!res.calcIsScreen) fail('the screen figures were not put back');
  if(res.backfillKeys !== 0) fail('an empty job made PDFs');
  for(const [k, b] of Object.entries(res.files)){
    const f = path.join(OUT, 'job-file-' + k.replace(/[^\w]+/g, '-') + '.pdf');
    fs.writeFileSync(f, Buffer.from(b));
    if(Buffer.from(b).slice(0, 4).toString() !== '%PDF') fail(k + ' is not a PDF');
    console.log('wrote', f, b.length);
  }
  if(errors.length) fail('page errors: ' + errors.join(' | '));
  await browser.close(); server.close();
  if(!process.exitCode) console.log('PASS');
})();
