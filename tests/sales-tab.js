// Runs the Google Sheet script's "sales" tab part against a pretend
// workbook, answered by the real web_lead_sold_orders() in a throwaway
// local Postgres (socket /tmp/pg, port 5499, database t, with
// sql/web-leads-sold.sql already run). Never points at Supabase or Google.
//
//   node tests/sales-tab.js
const fs = require('fs');
const vm = require('vm');
const assert = require('assert');
const { execFileSync } = require('child_process');
const psql = (sql) => execFileSync('psql', ['-h', '/tmp/pg', '-p', '5499', '-U', 'postgres', '-d', 't', '-X', '-q', '-t', '-A',
  '-v', 'ON_ERROR_STOP=1', '-c', sql], { encoding: 'utf8' }).trim();
const lit = (s) => "'" + String(s).replace(/'/g, "''") + "'";
const load = (rows) => psql(`select web_lead_sales_load(${lit(JSON.stringify(rows))}, '{}')`);
const sale = (id, day, extra) => Object.assign({ OrderID: id, SalesDate: day, ClientName: 'C' + id,
  SiteAddress: id + ' Main St, Guelph, ON', ContactEmail: 'c' + id + '@x.ca', ContactPhone: '519 555 00' + id,
  Price: 1000 + id, InstallTime: '08:30', LastUpdated: day + ' 14:22', DepositTaken: true }, extra || {});

load([
  { estimate_id: 1, first_name: 'A', last_name: 'A', created_on: '2026-01-01', sold_on: '2026-02-01', price: 1, sale: sale(11, '2026-02-01') },
  { estimate_id: 2, first_name: 'B', last_name: 'B', created_on: '2026-01-01', sold_on: '2026-01-15', price: 1, sale: sale(12, '2026-01-15') },
  { estimate_id: 3, first_name: 'C', last_name: 'C', created_on: '2026-01-01', price: 1, sale: sale(13, '2026-01-20') }, // not sold
]);

function makeSheet(name, rows) {
  rows = rows || [];
  let frozen = 0; const fmts = [];
  const s = {
    name, rows, fmts, get frozen() { return frozen; },
    getName: () => name,
    getLastRow: () => rows.length,
    setFrozenRows(n) { frozen = n; },
    getDataRange: () => ({ getValues: () => rows.map((r) => r.slice()) }),
    getRange(r, c, nr = 1, nc = 1) {
      return {
        setValues(v) { assert.strictEqual(v.length, nr); v.forEach((row, i) => { assert.strictEqual(row.length, nc);
          const t = (rows[r - 1 + i] ||= []); row.forEach((x, j) => { t[c - 1 + j] = x; }); }); return this; },
        setNumberFormat(f) { fmts.push([r, c, nr, f]); return this; },
      };
    },
  };
  return s;
}
function makeBook(sheets) {
  const b = { sheets };
  b.getSheets = () => b.sheets;
  b.insertSheet = (n, i) => { const s = makeSheet(n); b.sheets.splice(i, 0, s); return s; };
  return b;
}
let book;
const log = [];
const ctx = {
  Logger: { log: (f, ...a) => { let i = 0; log.push(String(f).replace(/%s/g, () => a[i++])); } },
  PropertiesService: { getScriptProperties: () => ({ getProperty: () => 'k' }) },
  SpreadsheetApp: { getActiveSpreadsheet: () => book },
  LockService: { getScriptLock: () => ({ tryLock: () => true, releaseLock() {} }) },
  ScriptApp: { getProjectTriggers: () => [], newTrigger: () => ({ timeBased: () => ({ atHour: () => ({ everyDays: () => ({ inTimezone: () => ({ create() {} }) }) }) }) }) },
  Utilities: { formatDate: (d) => d.toISOString().slice(0, 16) },
  UrlFetchApp: {
    fetch(url, o) {
      assert.strictEqual(JSON.parse(o.payload).action, 'sold_orders');
      const orders = JSON.parse(psql('select web_lead_sold_orders()'));
      return { getResponseCode: () => 200, getContentText: () => JSON.stringify({ orders, sales_sent_at: new Date().toISOString() }) };
    },
  },
};
vm.createContext(ctx);
vm.runInContext(fs.readFileSync(__dirname + '/../apps-script/gidc-web-leads.gs', 'utf8'), ctx);
const cols = ctx.SETTINGS.salesColumns;

// 1. the tab as it is: their headings, two old orders (one a dealer), a notes column
const form = makeSheet('Sheet1', [['Date', 'Email'], ['x', 'y']]);
const old = makeSheet('Sales', [cols.concat(['Notes']),
  cols.map((h) => (h === 'OrderID' ? 11 : h === 'ClientName' ? 'typed by hand' : '')).concat(['call back']),
  cols.map((h) => (h === 'OrderID' ? '900' : h === 'ClientName' ? 'SFD dealer' : '')).concat([''])]);
book = makeBook([form, old]);

ctx.checkSalesTab();
assert.ok(log.some((l) => l.includes('1 new sold order(s) to add')), log.join('\n'));
assert.ok(log.some((l) => l.includes('1 order(s) on the tab are not in the Access list')), log.join('\n'));
assert.strictEqual(old.rows.length, 3, 'check wrote');

ctx.turnOnSalesTab();
assert.strictEqual(old.rows.length, 4);
assert.strictEqual(old.rows[1][cols.indexOf('ClientName')], 'typed by hand', 'old row changed');
assert.strictEqual(old.rows[1][cols.length], 'call back', 'notes lost');
assert.strictEqual(old.rows[2][cols.indexOf('ClientName')], 'SFD dealer', 'old row removed');
const added = old.rows[3];
assert.strictEqual(added[cols.indexOf('OrderID')], 12);
assert.strictEqual(added[cols.indexOf('SiteAddress')], '12 Main St, Guelph, ON');
assert.strictEqual(added[cols.indexOf('Price')], 1012);
assert.strictEqual(Object.prototype.toString.call(added[cols.indexOf('SalesDate')]), '[object Date]');
assert.strictEqual(added[cols.indexOf('SalesDate')].getDate(), 15);
assert.strictEqual(added[cols.indexOf('InstallTime')], '08:30');
assert.strictEqual(added[cols.indexOf('DepositTaken')], true);
assert.strictEqual(added[cols.length], '', 'notes column filled');
assert.strictEqual(form.rows.length, 2, 'form tab touched');

// 2. run again: nothing added
ctx.refreshSalesTab();
assert.strictEqual(old.rows.length, 4);

// 3. a new sale the next day goes on the end
load([
  { estimate_id: 1, first_name: 'A', last_name: 'A', created_on: '2026-01-01', sold_on: '2026-02-01', price: 1, sale: sale(11, '2026-02-01') },
  { estimate_id: 2, first_name: 'B', last_name: 'B', created_on: '2026-01-01', sold_on: '2026-01-15', price: 1, sale: sale(12, '2026-01-15') },
  { estimate_id: 4, first_name: 'D', last_name: 'D', created_on: '2026-03-01', sold_on: '2026-03-02', price: 1, sale: sale(14, '2026-03-02') },
]);
ctx.refreshSalesTab();
assert.strictEqual(old.rows.length, 5);
assert.strictEqual(old.rows[4][cols.indexOf('OrderID')], 14);

// 4. no tab at all: made at the end with the headings, oldest sale first
book = makeBook([makeSheet('Sheet1', [['Date']])]);
ctx.refreshSalesTab();
const t = book.sheets[1];
assert.strictEqual(book.sheets[0].name, 'Sheet1');
assert.strictEqual(t.name, 'sales');
assert.strictEqual(JSON.stringify(t.rows[0]), JSON.stringify(cols));
assert.strictEqual(JSON.stringify(t.rows.slice(1).map((r) => r[0])), JSON.stringify([12, 11, 14]));

// 5. a tab missing some columns gets them at the end
book = makeBook([makeSheet('Sheet1'), makeSheet('sales', [['OrderID', 'ClientName', 'My Notes']])]);
ctx.refreshSalesTab();
const m = book.sheets[1];
assert.strictEqual(JSON.stringify(m.rows[0].slice(0, 3)), JSON.stringify(['OrderID', 'ClientName', 'My Notes']));
assert.strictEqual(m.rows[0].length, 2 + 1 + cols.length - 2);
assert.strictEqual(m.rows[1][1], 'C12');
assert.strictEqual(m.rows[1][2], '');
console.log('sales tab: all checks passed');
