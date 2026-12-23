// Portal 2.25: a split part's workbook for Access.
//   node tests/split-part-upload.js [path to index.html]
// Builds Andrew's SFD Part 2 (doors 4, 12, 13, 18) and an ordinary order,
// prints the file name and checks the upload block line numbers are unique.
// With OLD=<older index.html> it also compares every cell with that build.
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const file = process.argv[2] || path.join(__dirname, '..', 'dealer-portal', 'index.html');
const pages = {'/': fs.readFileSync(file, 'utf8')};
if(process.env.OLD) pages['/old'] = fs.readFileSync(process.env.OLD, 'utf8');
const server = http.createServer((q, r) => {
  const p = q.url.split('?')[0];
  if(p === '/version.txt'){ r.setHeader('Content-Type','text/plain'); return r.end(''); }
  r.setHeader('Content-Type', 'text/html'); r.end(pages[p] || pages['/']);
}).listen(8717);
const row = (n, loc, qty, type, style, w, h) => ({opening: String(n), location: loc, qty, productType: '1.375 Stile and Rail',
  doorType: type, doorStyle: style, width: w, height: h, reRail: 'NO', reStile: 'NO'});
const ORDERS = [
  {id:'o2', dealer_id:'D1', customer_name:'SFD', order_ref:'Jane Smith Part 2', split_of:'o1', split_part:2, status:'submitted', created_at:'2026-12-01',
   form:{rows:[row(4,'BR1 CL',2,'Double Swing AST','2 Panel True Shaker','24','80'), row(12,'PRIMARY CL',2,'Double Swing AST','2 Panel True Shaker','18','80'),
               row(13,'PRIMARY BATH',2,'Double Swing AST','2 Panel True Shaker','18','80'), row(18,'PRIMARY BATH CL',1,'Double Pivot','1 Panel True Shaker','21.25','96.75')]}},
  {id:'o1', dealer_id:'D1', customer_name:'SFD', order_ref:'Jane Smith Part 1', split_part:1, status:'submitted', created_at:'2026-12-01',
   form:{rows:[row(1,'A',1,'Single Swing','2 Panel True Shaker','30','80'), row(2,'B',1,'Single Swing','2 Panel True Shaker','30','80')]}},
  {id:'o3', dealer_id:'D1', customer_name:'SFD', order_ref:'Maria Cortes', status:'submitted', created_at:'2026-12-01',
   form:{rows:[row(1,'A',1,'Single Swing','2 Panel True Shaker','30','80'), row(2,'B',2,'Double Swing AST','2 Panel True Shaker','24','80')]}}];
async function build(page, url){
  await page.goto(url);
  for(let t = 0; t < 5; t++){
    await page.waitForLoadState('networkidle');
    const out = await page.evaluate(os => os.map(o => {
      const wb = workbookBytes(o), zip = fflate.unzipSync(wb.bytes), strs = sharedStrings(zip);
      const sheets = {};
      Object.keys(zip).filter(k => /worksheets\/sheet\d+\.xml$/.test(k)).forEach(k => sheets[k] = sheetValues(zip, new RegExp(k.replace(/\./g,'\\.') + '$'), strs));
      return {name: wb.name, build: BUILD, sheets};
    }), ORDERS).catch(e => null);
    if(out) return out;
  }
  throw new Error('page never settled');
}
(async () => {
  const b = await chromium.launch(), page = await b.newPage();
  await page.route('https://*.supabase.co/**', r => r.fulfill({status:200, contentType:'application/json', body:'[]'}));
  const now = await build(page, 'http://localhost:8717/');
  let bad = 0;
  now.forEach((o, n) => {
    const up = o.sheets['xl/worksheets/sheet1.xml'];
    const nums = []; for(let r = 37; r <= 62; r++) nums.push(up['B' + r]);
    const dup = nums.filter((x, i) => nums.indexOf(x) !== i);
    console.log(o.build, '|', o.name, '| B37:B62 =', nums.join(','), dup.length ? 'DUPLICATES ' + dup : 'unique');
    if(dup.length) bad++;
  });
  if(process.env.OLD){
    const old = await build(page, 'http://localhost:8717/old');
    now.forEach((o, n) => {
      const diffs = [];
      Object.keys(o.sheets).forEach(k => {
        const a = old[n].sheets[k] || {}, c = o.sheets[k];
        new Set([...Object.keys(a), ...Object.keys(c)]).forEach(ref => {
          if(String(a[ref]) !== String(c[ref])) diffs.push(k.split('/').pop() + '!' + ref + ' ' + a[ref] + ' -> ' + c[ref]);
        });
      });
      console.log(ORDERS[n].order_ref + ': name ' + old[n].name + ' -> ' + o.name + ', ' + diffs.length + ' cells differ' + (diffs.length ? ':\n  ' + diffs.join('\n  ') : ''));
    });
  }
  await b.close(); server.close();
  process.exit(bad ? 1 : 0);
})();
