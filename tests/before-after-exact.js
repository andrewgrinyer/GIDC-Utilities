// Quotation Utility 2.99.9: the exact after made by the app. Feeds a photo and
// the door corners (standing in for the function and the AI finder), and saves
// the straightened before and the exact after to look at.
//   node tests/before-after-exact.js photo.jpg "tlx,tly,trx,try,brx,bry,blx,bly" (0 to 1000) outdir [style] [handleStyle] [colour] [doorType]
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'measurement-app');
const [photo, cs, out, style = '1 Panel True Shaker', hstyle = 'R -Latitude Collins', hw = 'Chrome', dtype = 'Double Swing AST'] = process.argv.slice(2);
const server = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p);
  if(!fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  let body = fs.readFileSync(f);
  if(p === '/index.html') body = body.toString('utf8').replace("supabaseUrl: 'https://baakegbtuygtldksmant.supabase.co'", "supabaseUrl: ''");
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : p.endsWith('.png') ? 'image/png' : p.endsWith('.jpg') ? 'image/jpeg' : 'text/html');
  r.end(body);
});
(async () => {
  await new Promise(ok => server.listen(0, ok));
  const browser = await chromium.launch();
  const page = await browser.newPage();
  const errors = []; page.on('pageerror', e => errors.push(String(e)));
  await page.goto('http://127.0.0.1:' + server.address().port + '/'); await page.waitForTimeout(300);
  const c = cs.split(',').map(Number);
  const res = await page.evaluate(async ({img, c, style, hstyle, hw, dtype}) => {
    state.me = {name:'admin', role:'admin'};
    const j = newJob(); j.inHome = false; j.openings = []; j.id = 'test-job';
    const op = newOpening(1, null, j);
    Object.assign(op, {location:'Hall', existingType:dtype, openW:'60.5', openH:'81', cond:'Jamb'});
    Object.assign(op.options[0].v, {doorType:dtype, productType:'1.375 Hollow', doorStyle:style, install:'YES',
      paintColour:'STD White', handleType:'Passage/Dummy', handleStyle:hstyle, hwColour:hw});
    applyQtyRule(op); j.openings.push(op); state.job = j;
    let sent = null;
    baCall = async b => {
      if(b.action === 'photo') return {ok:true, image:img, mime:'image/jpeg'};
      if(b.action === 'corners') return {ok:true, found:{found:true, tl:[c[0], c[1]], tr:[c[2], c[3]], br:[c[4], c[5]], bl:[c[6], c[7]], leaves:0, handles:[]}}; if(b.action === "photos") return {ok:true, photos:[]};
      if(b.action === 'make'){ sent = b; return {ok:true, before:'b', afters:['a1'], links:{}}; }
      return {ok:true}; };
    baState.pick = {id:'1', label:'Opening 1 Hall'}; baState.opId = '';
    await baMake(j);
    return {before:sent && sent.before, composite:sent && sent.composite, note:j.ba && j.ba.note, err:baState.err};
  }, {img:fs.readFileSync(photo).toString('base64'), c, style, hstyle, hw, dtype});
  fs.mkdirSync(out, {recursive:true});
  if(res.before) fs.writeFileSync(path.join(out, 'before.jpg'), Buffer.from(res.before, 'base64'));
  if(res.composite) fs.writeFileSync(path.join(out, 'after-exact.jpg'), Buffer.from(res.composite, 'base64'));
  console.log('exact made:', !!res.composite, ' note:', res.note || '', ' error:', res.err || '');
  console.log('errors', errors);
  if(!res.composite || errors.length) process.exitCode = 1;
  await browser.close(); server.close();
})();
