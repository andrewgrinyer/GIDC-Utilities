// Glissade and GDL Wood on a Grinyer order (portal 2.38, Andrew 20 Dec).
// Nothing leaves the machine.
//
//   node tests/gdl-upload.js
//
// Builds the order form in the page and checks the upload block Access reads
// (row 37 on): Door Core and Thickness 0, DoorTypeID, DoorStyleID,
// DoorProductTypeID, DoorModel and Production Status 15 for GDL lines; that
// the same lines resolve in the Write To Access plan; and that a stored
// "GDL" / "GDL ByPass" shows in the grid's lists instead of a blank cell.

const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const html = fs.readFileSync(path.join(__dirname, '..', 'dealer-portal', 'index.html'), 'utf8');
const server = http.createServer((q, r) => {
  const p = q.url.split('?')[0];
  if(p === '/version.txt'){ r.setHeader('Content-Type', 'text/plain');
    return r.end(fs.readFileSync(path.join(__dirname, '..', 'dealer-portal', 'version.txt'))); }
  r.setHeader('Content-Type', 'text/html'); r.end(html);
}).listen(8717);
// the lines exactly as a sold Quotation Utility job sends them
const gdl = (opening, type, style, qty, w) => ({id:'r' + opening, opening:String(opening), location:'Bed ' + opening + ' Clst', qty:qty,
  productType:'GDL', doorType:type, doorStyle:style, width:w, height:80, paintColour:'', reRail:'', reStile:'', fromJob:true});
const ORDER = {id:'o1', dealer_id:'D1', customer_name:'GIDC', order_ref:'Test Glissade', status:'submitted', created_at:'2026-12-20',
  form:{fromJob:{id:'j1'}, rows:[
    gdl(1, 'GDL ByPass', 'Glissade Square Style 4', 2, 60),
    gdl(2, 'GDL ByPass', 'Glissade Swept Style 9', 3, 100),
    gdl(3, 'GDL BiFold', 'Glissade Bifold Style 1', 1, 30),
    gdl(4, 'GDL ByPass', 'Economy (No Warranty)', 2, 60),
    gdl(5, 'GDL ByPass', 'Madori', 2, 60),
    gdl(6, 'GDL BiFold', 'Select', 2, 60),
    {id:'r7', opening:'7', location:'Bed 2', qty:1, productType:'1.375 Hollow', doorType:'Single Swing', doorStyle:'Mercer',
     width:30, height:80, paintColour:'Extra White', reRail:'NO', reStile:'NO', fromJob:true}]}};
const WANT = {   // row 37 on: E F H I Q R S
  37: '0 0 15 4 27 3 4', 38: '0 0 15 4 28 3 9', 39: '0 0 15 3 29 3 1',
  40: '0 0 15 4 93 3 0', 41: '0 0 15 4 22 2 0', 42: '0 0 15 3 20 2 0', 43: 'HC 1 3/8 " 1 1 52 1 0'
};
(async () => {
  const b = await chromium.launch();
  const page = await b.newPage();
  const errs = []; page.on('pageerror', e => errs.push(e.message));
  await page.route('https://*.supabase.co/**', r => r.fulfill({status:200, contentType:'application/json', body:'[]'}));
  await page.goto('http://localhost:8717/');
  let out = null;
  for(let tries = 0; tries < 5 && !out; tries++){
    await page.waitForLoadState("networkidle");
    out = await page.evaluate(o => {
      const wb = workbookBytes(o);
      const zip = fflate.unzipSync(wb.bytes);
      const strs = sharedStrings(zip);
      const v = sheetValues(zip, /xl\/worksheets\/sheet1\.xml$/, strs);
      const res = {build: BUILD, rows: {}, plan: [], lists: {}};
      for(let r = 37; r < 37 + o.form.rows.length; r++)
        res.rows[r] = ['E','F','H','I','Q','R','S'].map(c => v[c + r]).join(' ');
      res.qty = o.form.rows.map((x, i) => v['D' + (37 + i)]).join(',');
      o.form.rows.forEach((r, i) => { const l = awLine(r, i, o, true);
        res.plan.push([r.opening, l.typeId, l.productTypeId, l.styleIdHint, l.model, l.core, l.thickness, l.qty, l.problems.join('; ')].join(' | ')); });
      res.lists.productType = /value="GDL" selected/.test(opts('productType', 'GDL'));
      res.lists.doorType = /value="GDL ByPass" selected/.test(opts('doorType', 'GDL ByPass'));
      res.lists.dealerNoOffer = opts('doorType', 'Bypass').indexOf('GDL') === -1;
      return res;
    }, ORDER).catch(e => { console.log("retry:", e.message.split("\n")[0]); return null; });
  }
  console.log(out.build);
  let bad = 0;
  Object.keys(WANT).forEach(r => { const ok = out.rows[r] === WANT[r]; if(!ok) bad++;
    console.log((ok ? 'ok   ' : 'FAIL ') + 'row ' + r + ': ' + out.rows[r] + (ok ? '' : '   want ' + WANT[r])); });
  console.log('quantities (D):', out.qty);
  out.plan.forEach(p => console.log('plan', p));
  console.log('lists', out.lists);
  if(!out.lists.productType || !out.lists.doorType || !out.lists.dealerNoOffer) bad++;
  console.log('ERRORS:', errs);
  console.log(bad || errs.length ? 'FAILED' : 'ALL GOOD');
  await b.close(); server.close();
  process.exit(bad || errs.length ? 1 : 0);
})();
