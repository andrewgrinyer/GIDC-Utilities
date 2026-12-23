// Measurement app 2.98 sample: makes the estimate PDF (mini sales presentation) for a made up job.
//   node tests/estimate-presentation-sample.js out.pdf
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'measurement-app');
const server = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p);
  if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  let body = fs.readFileSync(f);
  if(p === '/index.html') body = body.toString('utf8').replace("supabaseUrl: 'https://baakegbtuygtldksmant.supabase.co'", "supabaseUrl: ''");
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : p.endsWith('.png') ? 'image/png' : p.endsWith('.jpg') ? 'image/jpeg' : 'text/html');
  r.end(body);
});
(async () => {
  await new Promise(ok => server.listen(0, ok));
  const url = 'http://127.0.0.1:' + server.address().port + '/';
  const browser = await chromium.launch();
  const page = await browser.newPage({viewport:{width:1280, height:900}});
  const errors = []; page.on('pageerror', e => errors.push(String(e)));
  await page.goto(url); await page.waitForTimeout(300);
  await page.evaluate(() => {
    state.me = {name:'admin', role:'admin'};
    const j = newJob(); Object.assign(j, {customer:'Sample Customer', address:'12 Maple Ave', city:'Burlington', phone:'905 555 0100',
      email:'sample@example.com', salesRep:'Andrew Grinyer', leadTime:'8-10 Weeks', docType:'Sales Contract - Cash Web Pricing'});
    j.inHome = false; j.openings = [];
    const add = (loc, type, W, H, style, ht, hs, col) => {
      const op = newOpening(j.openings.length + 1, null, j);
      Object.assign(op, {location:loc, existingType:type, openW:String(W), openH:String(H), cond:'Jamb'});
      Object.assign(op.options[0].v, {doorType:type, productType:'1.375 Hollow', doorStyle:style, install:'YES', paintColour:'STD White',
        handleType:ht, handleStyle:hs, hwColour:col});
      applyQtyRule(op); j.openings.push(op); return op;
    };
    add('Master Bed', 'Single Swing', 30.25, 81, 'Kingston', 'Privacy', 'R - Accent Camelot', 'Matte Black');
    add('Master Bath', 'Single Swing', 28.25, 81, 'Kingston', 'Privacy', 'R - Accent Camelot', 'Matte Black');
    add('Bed 1', 'Single Swing', 30.25, 81, 'Kingston', 'Privacy', 'R - Accent Camelot', 'Matte Black');
    add('Bed 1 Clst', 'Bifold', 48, 81, 'Kingston', 'Bifold Knob', 'N/A', 'Matte Black');
    add('Pantry', 'Single Swing', 24.25, 81, 'Bonneville', 'Passage', 'R - Accent Camelot', 'Matte Black');
    add('Office', 'Double Swing AST', 60.5, 81, 'Columbia', 'Passage/Dummy', 'R - Accent Camelot', 'Matte Black');
    state.job = j; state.view = 'job'; render();
  });
  await page.click('[data-review]'); await page.waitForFunction(() => state.reviewReady, null, {timeout:30000});
  const b = await page.evaluate(async () => Array.from(await contractPdf(state.job, {quote:true, blank:true})));
  fs.writeFileSync(process.argv[2], Buffer.from(b));
  console.log('bytes', b.length, 'errors', errors);
  await browser.close(); server.close();
})();
