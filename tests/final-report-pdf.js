// Final Measure 1.33: makes a Final Measurement Report from a sample order, no network.
// node tests/final-report-pdf.js  -> /tmp/samp/final-report.pdf
const { chromium } = require('playwright'); const http = require('http'), fs = require('fs'), path = require('path');
const root = path.join(__dirname, '..', 'final-measure');
const srv = http.createServer((q, s) => { const f = path.join(root, decodeURIComponent(q.url.split('?')[0]).replace(/^\/$/, '/index.html'));
  if(!fs.existsSync(f)) { s.writeHead(404); return s.end(); } s.writeHead(200, {'Content-Type': f.endsWith('.js') ? 'text/javascript' : 'text/html'}); s.end(fs.readFileSync(f)); });
srv.listen(0, async () => {
  const b = await chromium.launch(), p = await b.newPage();
  await p.route(/supabase\.co/, r => r.fulfill({status: 401, body: '{}'}));
  await p.goto('http://localhost:' + srv.address().port + '/');
  const out = await p.evaluate(async () => {
    const o = {id: 'o1', order_ref: 'SFD 5310 Sample', customer_addr: '12 Maple Street', customer_city: 'Hamilton, ON L8P 1A1',
      form: {fromJob: {id: 'j1', rep: 'Michael', sold_on: '2026-12-12', order_no: '5310', phone: '905 555 0100', email: 'pat@example.com'},
        finalMeasure: {confirmedAt: '2026-12-24T15:30:00.000Z', confirmedBy: 'Kevin', measuredBy: 'Kevin',
          changes: [{opening: '1', changes: ['Opening width 36" to 36.25"'], flags: []}],
          closets: {c1: {number: 'C1', location: 'Primary Bedroom', sold: {dims: {A: '60', B: '24'}, ceiling: '96'}, dims: {A: '60.25', B: '24'}, heights: {A: '95.5', B: '96'}, ceiling: '95.5', note: 'Outlet on wall B'}}},
        rows: [
          {id: 'r1', opening: '1', location: 'Hall Closet', doorType: 'Bypass', doorStyle: 'Shaker 1 Panel', qty: 2, paintColour: 'Extra White', handleType: 'Finger Pull Round', hwColour: 'Matte Black',
           sold: {openW: '36', openH: '80.5'}, final: {wT: '36.25', wM: '36.125', wB: '36.25', hL: '80.5', hM: '80.625', hR: '80.5', dgA: '88', dgB: '88.125', openW: '36.25', openH: '80.5', doorH: '80', front: 'L', note: 'Baseboard on left', at: Date.now(), by: 'Kevin'}},
          {id: 'r2', opening: '2', location: 'Bedroom', doorType: 'Single Swing Pre Hung', doorStyle: 'Shaker 1 Panel', qty: 1, paintColour: 'Extra White', handleType: 'Passage', handleStyle: 'R - Bell Standard', hwColour: 'Matte Black',
           sold: {openW: '32', openH: '81', swing: 'LI', slabW: '30'}, final: {openW: '32', openH: '81', slabW: '30', doorH: '80', swing: 'RI', hQty: 3, hSize: '3.5_R0.2500', floorReveal: '0.5000', paintChosen: 'Pure White', handle: 'ok', at: Date.now(), by: 'Kevin'}}]}};
    applyOptions(o.form.rows[0].final ? o.form.rows[0] : o.form.rows[0]);
    const bytes = await finalPdf(o);
    const doc = await PDFLib.PDFDocument.load(bytes);
    return {b64: btoa(String.fromCharCode(...bytes)), pages: doc.getPageCount()};
  });
  fs.writeFileSync('/tmp/samp/final-report.pdf', Buffer.from(out.b64, 'base64'));
  console.log(out.pages >= 1 ? 'PASS' : 'FAIL', 'final report pages', out.pages);
  await b.close(); srv.close();
});
