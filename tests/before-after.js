// Quotation Utility 2.99.5/2.99.6: Before And After. Makes the estimate for a made up job
// with Before And After pictures ticked, checks the page is there (and not when
// none are ticked), and checks the review screen card and the rep's sheet.
//   node tests/before-after.js out.pdf [shot.png]
// The edge function is not called: its answers are stood in for, with pictures
// from tests/fixtures/before-after.
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'measurement-app'), FIX = path.join(__dirname, 'fixtures', 'before-after');
const server = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = p.startsWith('/fix/') ? path.join(FIX, p.slice(5)) : path.join(DIR, p);
  if(!fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  let body = fs.readFileSync(f);
  if(p === '/index.html') body = body.toString('utf8').replace("supabaseUrl: 'https://baakegbtuygtldksmant.supabase.co'", "supabaseUrl: ''");
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : p.endsWith('.png') ? 'image/png' : p.endsWith('.jpg') ? 'image/jpeg' : 'text/html');
  r.end(body);
});
(async () => {
  await new Promise(ok => server.listen(0, ok));
  const url = 'http://127.0.0.1:' + server.address().port + '/';
  const browser = await chromium.launch();
  const page = await browser.newPage({viewport:{width:1100, height:900}});
  const errors = []; page.on('pageerror', e => errors.push(String(e)));
  await page.goto(url); await page.waitForTimeout(300);
  await page.evaluate(() => {
    state.me = {name:'admin', role:'admin'};
    const j = newJob(); Object.assign(j, {customer:'Sample Customer', address:'12 Maple Ave', city:'Burlington', phone:'905 555 0100',
      email:'sample@example.com', salesRep:'Andrew Grinyer', leadTime:'8-10 Weeks', docType:'Sales Contract - Cash Web Pricing'});
    j.inHome = false; j.openings = [];
    const op = newOpening(1, null, j);
    Object.assign(op, {location:'Hall Closet', existingType:'Double Swing AST', openW:'60.5', openH:'81', cond:'Jamb'});
    Object.assign(op.options[0].v, {doorType:'Double Swing AST', productType:'1.375 Hollow', doorStyle:'1 Panel True Shaker', install:'YES',
      paintColour:'STD White', handleType:'Passage/Dummy', handleStyle:'R -Latitude Collins', hwColour:'Chrome'});
    applyQtyRule(op); j.openings.push(op);
    state.job = j; state.view = 'job';
    const d = baDoor(op);
    window.__door = d;
    j.ba = {op:op.id, label:'Opening 1 Hall Closet', photo:'1', before:'x/b.jpg', straightened:true, note:'',
      afters:[{path:'x/a1.jpg', on:true}, {path:'x/a2.jpg', on:true}, {path:'x/a3.jpg', on:true}], words:d.words,
      styleFile:d.styleFile, handleFile:d.handleFile, at:new Date().toISOString()};
    // stand in for the edge function
    baLinks = async () => Object.assign(baState.links, {'x/b.jpg':'/fix/before.jpg', 'x/a1.jpg':'/fix/after1.jpg', 'x/a2.jpg':'/fix/after2.jpg', 'x/a3.jpg':'/fix/after3.jpg'});
    window.SB = true;
    render();
  });
  const door = await page.evaluate(() => window.__door && {door:window.__door.door, refs:window.__door.refs, words:window.__door.words});
  console.log('door sent to the function:', JSON.stringify(door));
  await page.click('[data-review]'); await page.waitForFunction(() => state.reviewReady, null, {timeout:30000});
  const card = await page.evaluate(() => (document.querySelector('.ba-card') || {}).textContent || '');
  console.log('card:', card);
  const pages = async () => page.evaluate(async () => { const b = await contractPdf(state.job, {quote:true, blank:true});
    const d = await PDFLib.PDFDocument.load(b); return {n:d.getPageCount(), bytes:Array.from(b)}; });
  const two = await pages();
  fs.writeFileSync(process.argv[2], Buffer.from(two.bytes));
  await page.evaluate(() => { state.job.ba.afters.forEach(a => a.on = false); });
  const none = await page.evaluate(async () => (await PDFLib.PDFDocument.load(await contractPdf(state.job, {quote:true, blank:true}))).getPageCount());
  await page.evaluate(() => { state.job.ba.afters[0].on = true; });
  const one = await pages();
  fs.writeFileSync(process.argv[2].replace(/\.pdf$/, '-one.pdf'), Buffer.from(one.bytes));
  // stale: the style changes after the pictures were made
  await page.evaluate(() => { state.job.openings[0].options[0].v.doorStyle = 'Kingston'; });
  const stale = await page.evaluate(async () => (await PDFLib.PDFDocument.load(await contractPdf(state.job, {quote:true, blank:true}))).getPageCount());
  await page.evaluate(() => { state.job.openings[0].options[0].v.doorStyle = '1 Panel True Shaker'; });
  console.log('pages: three ticked', two.n, ' one ticked', one.n, ' none ticked', none, ' door changed', stale);
  if(!(two.n === none + 1 && one.n === none + 1 && stale === none)) { console.log('FAIL page count'); process.exitCode = 1; }
  // the rep's review sheet
  await page.evaluate(async () => { baState.step = 'review'; await baLinks(state.job, []); baSheet(); });
  await page.waitForTimeout(500);
  const warn = await page.evaluate(() => (document.querySelector('.ba-warn') || {}).textContent || '');
  console.log('warning:', warn);
  if(process.argv[3]) await page.screenshot({path:process.argv[3]});
  // 2.99.7: the pictures in the review card and the full screen view
  await page.evaluate(() => { baState.step = null; baSheet(); });
  await page.evaluate(async () => { await baLinks(state.job, []); const d = document.createElement('div'); d.className = 'card ba-card'; d.id = 'strip-test';
    d.innerHTML = baStrip(state.job); document.querySelector('.pw, main, body').prepend(d); });
  const strip = await page.$$eval('#strip-test figure', f => f.map(x => x.textContent.trim()));
  console.log('card pictures:', strip);
  if(strip.length !== 4) { console.log('FAIL strip'); process.exitCode = 1; }
  await page.click('#strip-test [data-bav="2"]'); await page.waitForSelector('#ba-view img');
  if(process.argv[3]) { await page.waitForTimeout(300); await page.screenshot({path:process.argv[3].replace(/\.png$/, '-view.png')}); }
  const before = await page.evaluate(() => state.job.ba.afters[1].on);
  await page.click('#ba-view [data-batick]');
  const after = await page.evaluate(() => state.job.ba.afters[1].on);
  await page.click('#ba-view [data-ba="vnext"]');
  const cap = await page.$eval('#ba-view div', d => d.textContent);
  await page.click('#ba-view [data-ba="vclose"]');
  const gone = await page.evaluate(() => !document.getElementById('ba-view'));
  console.log('view: tick', before, '->', after, ' next shows', cap, ' closed', gone);
  if(before === after || !/After 3/.test(cap) || !gone) { console.log('FAIL view'); process.exitCode = 1; }
  await page.evaluate(() => document.getElementById('strip-test').remove());
  // 2.99.6: photos with no "Opening N" name, and a photo taken on the phone
  const fixB64 = fs.readFileSync(path.join(FIX, 'before.jpg')).toString('base64');
  await page.evaluate(fixB64 => {
    window.__sent = [];
    baCall = async b => { window.__sent.push(b);
      if(b.action === 'photos') return {ok:true, total:2, photos:[{id:'7', label:'', thumb:'/fix/before.jpg', web:'/fix/before.jpg'},
                                                      {id:'8', label:'Opening 1 Hall Closet', thumb:'/fix/before.jpg', web:'/fix/before.jpg'}]};
      if(b.action === 'photo') return {ok:true, image:fixB64, mime:'image/jpeg'};
      if(b.action === 'corners') return {ok:true, found:{found:true, tl:[150, 120], tr:[850, 120], br:[850, 950], bl:[150, 950], handles:[]}};
      if(b.action === 'make') return {ok:true, before:'x/b.jpg', afters:['x/a1.jpg','x/a2.jpg','x/a3.jpg'], links:{}, straightened:true};
      return {ok:true, links:{}}; };
  }, fixB64);
  await page.evaluate(() => baStart(state.job)); await page.waitForSelector('[data-ba="pick"]');
  if(process.argv[3]) await page.screenshot({path:process.argv[3].replace(/\.png$/, '-photos.png')});
  const tiles = await page.$$eval('[data-ba="pick"]', b => b.map(x => x.textContent + (x.disabled ? ' DISABLED' : '')));
  console.log('photo tiles:', tiles);
  await page.click('[data-ba="pick"][data-bai="0"]');
  const off = await page.$eval('[data-ba="make"]', b => b.disabled);
  await page.selectOption('[data-baop]', {index:1});
  const on = await page.$eval('[data-ba="make"]', b => b.disabled);
  console.log('unnamed photo: make disabled before picking the opening', off, ' after', on);
  if(!(off && !on)) { console.log('FAIL opening pick'); process.exitCode = 1; }
  await page.click('[data-ba="make"]'); await page.waitForFunction(() => baState.step === 'review');
  await page.click('[data-ba="done"]');
  await page.evaluate(() => baStart(state.job)); await page.waitForSelector('[data-ba="upload"]');
  await page.click('[data-ba="upload"]');
  await page.setInputFiles('#ba-file', path.join(FIX, 'before.jpg'));
  await page.waitForSelector('[data-baop]');
  await page.selectOption('[data-baop]', {index:1});
  await page.click('[data-ba="make"]'); await page.waitForFunction(() => baState.step === 'review');
  const sent = await page.evaluate(() => window.__sent.filter(b => b.action === 'make').map(b => ({label:b.label, composite:(b.composite || '').length, before:(b.before || '').length, style:(b.refImages.style || '').length})));
  const asked = await page.evaluate(() => window.__sent.filter(b => b.action === 'photo').map(b => b.photo));
  console.log('make calls:', JSON.stringify(sent));
  console.log('photos fetched from CompanyCam:', asked);
  if(!(sent.length === 2 && asked.length === 1 && asked[0] === '7' && sent.every(x => x.composite > 1000 && x.before > 1000) && sent[1].label === 'Opening 1 Hall Closet' && sent[0].style > 10683 * 4 / 3 * 1.5)) { console.log('FAIL make calls'); process.exitCode = 1; }
  // 2.99.10: no doorway found = no pictures, and the reason is shown
  await page.evaluate(() => { const old = baCall; baCall = async b => b.action === 'corners' ? {ok:true, found:{found:false}, note:'The door finder did not work: test'} : old(b);
    baState.step = 'confirm'; baState.pick = {id:'7', label:''}; baState.opId = state.job.openings[0].id; });
  const n0 = await page.evaluate(() => window.__sent.filter(b => b.action === 'make').length);
  await page.evaluate(() => baMake(state.job));
  const nf = await page.evaluate(() => ({err:baState.err, step:baState.step, makes:window.__sent.filter(b => b.action === 'make').length}));
  console.log('not found:', JSON.stringify(nf));
  if(nf.makes !== n0 || nf.step !== 'confirm' || !/No pictures were made/.test(nf.err)) { console.log('FAIL not found'); process.exitCode = 1; }
  console.log('errors', errors);
  if(errors.length) process.exitCode = 1;
  await browser.close(); server.close();
})();
