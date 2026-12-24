// Dealer portal 2.56 (Andrew 23 Dec 2026): bifold tracks at the end of the
// skid packing list PDF, one line per track sticker (single 2AB, double 2AB
// + 2CD, premium the same). Loads the real portal page offline and calls its
// own packSequence, packTracks and packPdf. Nothing leaves the machine.
//   node tests/portal-bifold-tracks.js [pdf out]
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const ROOT = path.join(__dirname, '..');
const OUT = process.argv[2] || null;
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if (p.endsWith('/')) p += 'index.html';
  const f = path.join(ROOT, 'dealer-portal', p);
  if (!fs.existsSync(f)) { r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', /\.js$/.test(f) ? 'text/javascript' : 'text/html'); r.end(fs.readFileSync(f));
}).listen(8719);
const row = (opening, doorType, qty, width, location) => ({ opening, doorType, qty, width, height: 80, productType: 'Hollow Core Moulded', doorStyle: 'Bowery 5 Panel Shaker', location, paintColour: 'Chantilly Lace' });
const ORDERS = [{ id: 'o1', order_ref: 'CDC - Hull', customer_name: 'Hull', form: { rows: [
  row('3', 'Bifold', 1, 30, 'Front Hall Closet'), row('7', 'Bifold', 2, 60, 'Master Closet'), row('9', 'Single Swing', 1, 28, 'Bath'), row('11', 'Premium Bifold', 2, 72, 'Laundry')] } }];
let fails = 0; const ok = (c, m) => { console.log((c ? 'ok   ' : 'FAIL ') + m); if (!c) fails++; };
(async () => {
  const b = await chromium.launch(), pg = await b.newPage();
  pg.on('pageerror', e => console.log('page error: ' + e.message));
  await pg.route(/^https?:\/\/(?!127\.0\.0\.1)/, r => r.fulfill({ status: 200, contentType: 'application/json', body: '[]' }));
  await pg.goto('http://127.0.0.1:8719/'); await pg.waitForTimeout(800);
  const r = await pg.evaluate(orders => {
    const seq = packSequence(orders), t = packTracks(seq);
    let pdf = null; window.jspdf.jsPDF.API.save = function(){ pdf = this.output('datauristring'); };
    packPdf({ name: 'CDC Pallet 22', dealer: 'CDC' }, seq, 1);
    return { doors: seq.length, tracks: t.map(x => x.pack + ' ' + x.openLabel + ' ' + x.dtype + ' ' + x.trackOf + ' ' + x.width), pdf: pdf };
  }, ORDERS);
  console.log('     tracks: ' + r.tracks.join(' | '));
  ok(r.tracks.length === 5, 'five track lines: 1 single + 2 double + 2 premium double');
  ok(/^\d+ 3AB Single Bifold Track Track 1 of 1 30$/.test(r.tracks[0]) && / 7AB .* 60$/.test(r.tracks[1]) && / 7CD .*Track 2 of 2/.test(r.tracks[2]) && / 11CD /.test(r.tracks[4]), 'names 3AB, 7AB, 7CD, 11AB, 11CD with the opening width');
  ok(Number(r.tracks[0].split(' ')[0]) === r.doors + 1, 'tracks are numbered after every door');
  ok(!!r.pdf, 'the packing list PDF is made');
  if (OUT && r.pdf) fs.writeFileSync(OUT, Buffer.from(r.pdf.split(',')[1], 'base64'));
  await b.close(); srv.close();
  console.log(fails ? fails + ' FAILED' : 'all passed'); process.exit(fails ? 1 : 0);
})();
