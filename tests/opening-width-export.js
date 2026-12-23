// Measurement app 2.86: the Opening Width column (Pricing Sheet L, and so
// UploadTemplate Y) is the door opening as measured, as before 2.31.
//
//   node tests/opening-width-export.js
//   OLD=/path/to/older/index.html also downloads the same jobs from that
//   version and checks that column L is the only thing that changed.
//
// Prints PASS or FAIL per check and exits 1 on any failure.

const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http'), os = require('os');
const { execSync } = require('child_process');
const DIR = path.join(__dirname, '..', 'measurement-app');

function serve(indexFile){
  return http.createServer((q, r) => {
    let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
    const f = p === '/index.html' ? indexFile : path.join(DIR, p);
    if(!f.startsWith(DIR) && f !== indexFile || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
    let body = fs.readFileSync(f);
    if(p === '/index.html') body = body.toString('utf8')
      .replace("supabaseUrl: 'https://baakegbtuygtldksmant.supabase.co'", "supabaseUrl: ''");
    r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : 'text/html');
    r.end(body);
  });
}

let fails = 0;
const check = (name, ok, got) => {
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 600)));
  if(!ok) fails++;
};

// [location, type, product, style, openW, openH, cond]
const OPENINGS = [
  ['Foyer 1', 'Double Swing Dummy', '1.375 Hollow', 'Rosario', 62.25, 81, 'Jamb'],
  ['Foyer 2', 'Double Swing Dummy', '1.375 Hollow', 'Rosario', 64, 81, 'Jamb'],
  ['Bed 2', 'Single Swing', '1.375 Hollow', 'Kingston', 30.5, 82, 'Jamb'],
  ['Den', 'Double Swing AST', '1.375 Solid', 'Kingston', 62, 82, 'Rough Opening'],
  ['Bed 2 Clst', 'Bifold', '1.375 Hollow', 'Kingston', 48.25, 80.5, 'Jamb'],
  ['Hall Clst', 'ByPass', '1.375 Hollow', 'Kingston', 60.375, 81, 'Jamb'],
  ['Laundry', 'Pocket', '1.375 Hollow', 'Kingston', 29.5, 81, 'Jamb'],
];

async function workbook(indexFile){
  const server = serve(indexFile);
  await new Promise(ok => server.listen(0, ok));
  const browser = await chromium.launch();
  const page = await browser.newPage({acceptDownloads:true});
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  await page.goto('http://127.0.0.1:' + server.address().port + '/'); await page.waitForTimeout(300);
  await page.evaluate(list => {
    state.me = {name:'admin', role:'admin'};
    const j = newJob(); j.customer = 'Width Test'; j.address = '1 Main St'; j.city = 'Milton'; j.phone = '519 555 0100';
    j.docType = 'Sales Contract - Cash BOGO'; j.inHome = false; j.openings = [];
    list.forEach(([loc, type, prod, style, W, H, cond]) => {
      const op = newOpening(j.openings.length + 1, null, j);
      Object.assign(op, {location:loc, existingType:type, openW:String(W), openH:String(H), cond});
      Object.assign(op.options[0].v, {doorType:type, productType:prod, doorStyle:style, install:'YES', paintColour:'STD White',
        handleType:/Bifold/.test(type) ? 'Bifold Knob' : /Dummy/.test(type) ? 'Dummy' : 'Passage'});
      applyQtyRule(op); j.openings.push(op);
    });
    // an older job typed before 2.31 keeps its typed width
    const old = newOpening(j.openings.length + 1, null, j); delete old.openW; delete old.openH;
    Object.assign(old, {location:'Old typed', width:'31 1/2', height:'80'});
    Object.assign(old.options[0].v, {doorType:'Single Swing', productType:'1.375 Hollow', doorStyle:'Kingston', install:'YES'});
    j.openings.push(old);
    state.job = j; state.view = 'job'; render();
  }, OPENINGS);
  const [dl] = await Promise.all([page.waitForEvent('download'), page.evaluate(() => download(state.job))]);
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'ow-'));
  await dl.saveAs(path.join(tmp, 'job.xlsx'));
  const xml = execSync('unzip -p ' + JSON.stringify(path.join(tmp, 'job.xlsx')) + ' xl/worksheets/sheet3.xml').toString();
  await browser.close(); server.close();
  return {xml, errors, file:path.join(tmp, 'job.xlsx')};
}
const cells = xml => { const m = {}; (xml.match(/<c r="[A-Z]+\d+"[^>]*?(\/>|>.*?<\/c>)/g) || [])
  .forEach(c => { m[c.match(/r="([A-Z]+\d+)"/)[1]] = c; }); return m; };
const val = (m, ref) => { const c = m[ref] || ''; const v = c.match(/<v>([^<]*)<\/v>/) || c.match(/<t[^>]*>([^<]*)<\/t>/); return v ? v[1] : ''; };

(async () => {
  const now = await workbook(path.join(DIR, 'index.html'));
  if(process.env.KEEP) fs.copyFileSync(now.file, process.env.KEEP);
  const m = cells(now.xml);
  const want = ['62.25', '64', '30.5', '62', '48.25', '60.375', '29.5', '31 1/2'];
  want.forEach((w, i) => check('L' + (9 + i) + ' ' + OPENINGS.concat([['Old typed']])[i][0] + ' is the opening ' + w, val(m, 'L' + (9 + i)) === w, val(m, 'L' + (9 + i))));
  check('heights unchanged (door height)', val(m, 'J9') === '80' && val(m, 'J10') === '80', [val(m, 'J9'), val(m, 'J10')]);
  check('no page errors', !now.errors.length, now.errors);
  if(process.env.OLD){
    const was = await workbook(path.resolve(process.env.OLD));
    const a = cells(was.xml), refs = new Set(Object.keys(a).concat(Object.keys(m)));
    const diff = [...refs].filter(r => a[r] !== m[r]);
    console.log('cells that differ from the older version: ' + diff.map(r => r + ' ' + val(a, r) + ' -> ' + val(m, r)).join(', '));
    check('only Opening Width cells changed', diff.every(r => /^L\d+$/.test(r)), diff);
  }
  console.log(fails ? fails + ' FAILED' : 'ALL PASSED');
  process.exit(fails ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
