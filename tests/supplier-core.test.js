/* Supplier Door Orders shared rules (Tools 3.83). Run: node tests/supplier-core.test.js
   Andrew 22 Dec 2026: Elmira's date is the day the doors arrive at the shop;
   wanted 1 working day before the cut; green on or before Need By, yellow
   after it but before the cut, red on or after the cut. 2/2 = 26 inches. */
const fs = require('fs'), path = require('path');
const R = p => path.join(__dirname, '..', p);
const S = require(R('tools-site/supplier/sup-core.js'));
const P = require(R('tools-site/receiving/match.js'));
let fail = 0;
const eq = (name, got, want) => { const ok = JSON.stringify(got) === JSON.stringify(want); if (!ok) fail++; console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok ? '' : ': got ' + JSON.stringify(got) + ' want ' + JSON.stringify(want))); };
const SET = S.settingsFor([{vendor: 'Elmira', date_kind: 'arrival', transit_days: 0, need_days: 1}], 'Elmira');
const T = '2026-12-22';
// working days
eq('Need By of a Monday cut is the Friday', S.needBy('2027-01-18', SET), '2027-01-15');
eq('Need By of a Tuesday cut is the Monday', S.needBy('2027-01-19', SET), '2027-01-18');
eq('2 working days after Wednesday 1/27 is Friday 1/29', S.addWork('2027-01-27', 2), '2027-01-29');
eq('working days Friday to Monday = 1', S.workBetween('2027-01-15', '2027-01-18'), 1);
// colours
const st = (promised, cut, extra) => S.statusOf(Object.assign({promised, cut, today: T, hasSalesOrder: true}, extra || {}), SET).c;
eq('arrives on Need By = green', st('2027-01-15', '2027-01-18'), 'g');
eq('arrives the weekend before a Monday cut = yellow', st('2027-01-16', '2027-01-18'), 'y');
eq('arrives the day of the cut = red', st('2027-01-18', '2027-01-18'), 'r');
eq('arrives after the cut = red', st('2027-01-27', '2027-01-18'), 'r');
eq('TBD = yellow', st('TBD', '2027-01-18'), 'y');
eq('In Stock before Need By = green', st('In Stock', '2027-01-18'), 'g');
eq('received = blue', st('2027-01-27', '2027-01-18', {received: true}), 'b');
eq('no confirmation, cut in 14 days = red', S.statusOf({promised: null, cut: '2027-01-05', today: T, hasSalesOrder: false}, SET).c, 'r');
eq('no confirmation, cut in 30 days = yellow', S.statusOf({promised: null, cut: '2027-01-21', today: T, hasSalesOrder: false}, SET).c, 'y');
// moving dates: Bigus 5288 real dates, Elmira's new arrival 1/27
const now = {arrival: '2027-01-14', cut: '2027-01-18', prime: '2027-01-19', paint: '2027-01-19', pack: '2027-01-20'};
eq('suggested move keeps the planned spacing', S.suggestMove(now, now, '2027-01-27', SET), {arrival: '2027-01-27', cut: '2027-01-29', prime: '2027-02-01', paint: '2027-02-01', pack: '2027-02-02'});
eq('never a cut sooner than 1 working day after arrival', S.suggestMove({arrival: '2027-01-18', cut: '2027-01-18'}, {}, '2027-01-22', SET).cut, '2027-01-25');
eq('arrival before Need By needs no move', S.needsMove(now, '2027-01-12', SET), false);
eq('arrival after Need By needs a move', S.needsMove(now, '2027-01-18', SET), true);
// the Elmira confirmation 36033 (text as pdf.js reads it)
const lines = ['Order Confirmation', 'Date  Confirmation #', '2026-12-21  36033', 'Job Tag  P.O. No.', 'CDC JACOBS 9405', 'Qty  Description  Rate  Total',
  '2  Door 1-3/8 x 28" x 80" Rosario (Smooth) Hollow Core  83.73  167.46', '4  Door 1-3/8 x 30" x 80" Rosario (Smooth) Hollow Core  87.07  348.28',
  '4  Door 1-3/8 x 2/2 x 6/8 3-Panel Equal Primed Shaker #8433 Diffused White Laminate  198.38  793.52', 'Glass (DWL)', 'HST (ON) on sales  13.00%  170.20', 'Total  $1,479.46'];
const c = S.parseConfirmation(lines, P);
eq('reads the sales order', c.sales_order, '36033');
eq('reads the P.O.', c.po, 'CDC JACOBS 9405');
eq('confirmation date kept only as the day it was made', c.confirmation_date, '2026-12-21');
eq('three lines', c.lines.map(l => [l.qty, l.w, l.h, l.core]), [[2, 28, 80, 'HC'], [4, 30, 80, 'HC'], [4, 26, 80, '']]);
eq('a wrapped line is joined', /Glass \(DWL\)$/.test(c.lines[2].desc), true);
const acc = [1, 3].map(o => ({opening: o, style: 'Rosario', type: 'Single Swing', w: 28, h: 80, core: 'HC', qty: 1}))
  .concat([2, 4, 5, 6].map(o => ({opening: o, style: 'Rosario', type: 'Single Swing', w: 30, h: 80, core: 'HC', qty: 1})))
  .concat([{opening: 7, style: '3 Lite Privacy / 3 Lite DWL', type: 'ByPass', w: 26, h: 80, core: 'SC', qty: 4}]);
const m = S.compare(acc, c.lines);
eq('10 of 10 doors found', [m.found, m.ordered], [10, 10]);
eq('core not stated is flagged, not a failure', [m.level, m.rows[2].notes], ['warn', ['Core Not Stated (We Ordered Solid)']]);
const m2 = S.compare(acc, c.lines.slice(0, 2));
eq('a missing line is a problem', [m2.level, m2.rows[2].notes], ['bad', ['Not On The Confirmation']]);
// the copies on the dealer portal site are the same files
eq('portal supplier-core.js is the same file', fs.readFileSync(R('dealer-portal/supplier-core.js'), 'utf8') === fs.readFileSync(R('tools-site/supplier/sup-core.js'), 'utf8'), true);
eq('portal supplier-match.js is the same file', fs.readFileSync(R('dealer-portal/supplier-match.js'), 'utf8') === fs.readFileSync(R('tools-site/receiving/match.js'), 'utf8'), true);
console.log(fail ? fail + ' FAILED' : 'ALL PASSED'); process.exit(fail ? 1 : 0);
