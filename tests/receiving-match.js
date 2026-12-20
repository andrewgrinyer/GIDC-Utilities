// node tests/receiving-match.js : the packing slip reader's matching rules
const R = require('../tools-site/receiving/match.js');
let bad = 0;
const eq = (what, got, want) => { const ok = JSON.stringify(got) === JSON.stringify(want); if (!ok) bad++; console.log((ok ? 'ok   ' : 'FAIL ') + what + (ok ? '' : `\n     got  ${JSON.stringify(got)}\n     want ${JSON.stringify(want)}`)); };

const p = R.parseDesc('Door 1-3/8 x 2/4 x 8/0 1-Panel Primed Shaker #8401');
eq('Elmira size', [p.door, p.thick, p.w, p.h, p.key], [true, 1.375, 28, 96, ['1P', 'SHAKER']]);
eq('2/10 = 34', R.parseDesc('Door 1-3/8 x 2/10 x 8/0 1-Panel Primed Shaker #8401').w, 34);
eq('3/0 = 36', R.parseDesc('Door 1-3/8 x 3/0 x 6/8 Flush').h, 80);
eq('plain inches', [R.parseDesc('Door 28 x 80 Flush HC').w, R.parseDesc('Door 28 x 80 Flush HC').h], [28, 80]);
eq('tax line is not a door', R.parseDesc('HST (ON) on sales').door, false);

const orders = [
  { order_id: 5288, order_no: '5288', last_name: 'CDC Mukhopadhyaya', first_name: '1110', address1: '1110 Main St', sales_date: '2026-06-20', lines: [] },
  { order_id: 5290, order_no: '5290', last_name: 'CDC Mukhopadhyaya', first_name: '220', address1: '', sales_date: '2026-06-21', lines: [] },
  { order_id: 5100, order_no: '5100', last_name: 'SFD Smith', first_name: '44', sales_date: '2026-05-01', lines: [] },
  { order_id: 5200, order_no: '5200', last_name: 'Smith', first_name: 'John', address1: '44 Elm St', sales_date: '2026-05-02', lines: [] },
  { order_id: 5201, order_no: '5201', last_name: 'Smith', first_name: 'Ann', address1: '12 Oak St', sales_date: '2026-05-03', lines: [] },
];
eq('dealer codes', Object.keys(R.dealerCodes(orders)).sort(), ['CDC', 'SFD']);
eq('PO parse', R.parsePO('CDC MUKHOPADHYAYA 1110', R.dealerCodes(orders)), { code: 'CDC', last: 'MUKHOPADHYAYA', number: '1110', raw: 'CDC MUKHOPADHYAYA 1110' });
eq('dealer PO finds 5288 first', R.findOrders('CDC MUKHOPADHYAYA 1110', orders).list.map(x => x.order.order_id), [5288, 5290]);
eq('Grinyer PO finds Smith 44', R.findOrders('SMITH 44', orders).list[0].order.order_id, 5200);
eq('SFD PO finds SFD Smith', R.findOrders('SFD SMITH 44', orders).list[0].order.order_id, 5100);

// the slip from Andrew's photo against an order with those doors (one 30 short)
let id = 100, line = 10;
const L = (op, w, n, extra) => ({ id: line++, opening: String(op), type_id: 1, type: 'Single Swing', thick: '1 3/8', style: '1 Panel Shaker', order_w: w, order_h: 96, status: 'Ordered',
  panels: Array.from({ length: n }, (_, k) => ({ id: id++, position: n > 1 ? 'AB'[k] : 'A' })), ...extra });
const order = { order_id: 5288, lines: [L(1, 26, 1), L(2, 28, 1), L(3, 28, 1), L(4, 28, 1), L(5, 30, 1), L(6, 30, 1), L(7, 28, 1), L(8, 28, 1), L(9, 56, 0),
  L(10, 30, 1), L(11, 32, 1), L(12, 32, 1), L(13, 32, 1), L(14, 32, 1), L(15, 32, 1), L(16, 32, 1), L(17, 32, 1), L(18, 32, 1), L(19, 36, 1), L(20, 36, 1, { status: 'Received' }), L(21, 28, 2, { type_id: 2, type: 'Double Swing' })] };
const read = { lines: [
  { ordered: 1, invoiced: 1, description: 'Door 1-3/8 x 2/2 x 8/0 1-Panel Primed Shaker #8401' },
  { ordered: 6, invoiced: 6, description: 'Door 1-3/8 x 2/4 x 8/0 1-Panel Primed Shaker #8401' },
  { ordered: 3, invoiced: 2, description: 'Door 1-3/8 x 2/6 x 8/0 1-Panel Primed Shaker #8401' },
  { ordered: 8, invoiced: 8, description: 'Door 1-3/8 x 2/8 x 8/0 1-Panel Primed Shaker #8401' },
  { ordered: 1, invoiced: 1, description: 'Door 1-3/8 x 2/10 x 8/0 1-Panel Primed Shaker #8401' },
  { ordered: 2, invoiced: 2, description: 'Door 1-3/8 x 3/0 x 8/0 1-Panel Primed Shaker #8401' },
  { ordered: null, invoiced: null, description: 'HST (ON) on sales' } ] };
const m = R.matchSlip(read, order, {});
const D = (pid) => m.doors.find(d => d.panel === pid);
const show = (x) => x.picks.map(pk => R.doorName(D(pk.panel)) + (pk.received ? '' : ' back'));
eq('26 wide = door 1', show(m.lines[0]), ['Door 1']);
eq('28 wide x6 = 2,3,4,7,8 + one of the double', show(m.lines[1]).length, 6);
eq('30 wide: 3 ordered, 2 shipped, 1 back ordered', show(m.lines[2]), ['Door 5', 'Door 6', 'Door 10 back']);
eq('32 wide x8', show(m.lines[3]).length, 8);
eq('34 wide: nothing on the order', [m.lines[4].picks.length, m.lines[4].short], [0, 1]);
eq('36 wide: door 20 is already Received in Access, so 1 short', [show(m.lines[5]), m.lines[5].short], [['Door 19'], 1]);
eq('tax line ignored', m.lines[6].door, false);
const dec = R.decisions(m);
eq('received + back ordered counts', [dec.panels.length, dec.back.length], [1 + 6 + 2 + 8 + 1, 1]);
eq('already received here is skipped', R.matchSlip(read, order, { 100: true }).lines[0].picks.length, 0);
// bifold: a 30 set ordered as 30, supplier sends two 15 panels
const bf = { lines: [{ id: 1, opening: '1', type_id: 3, type: 'BiFold', order_w: 30, order_h: 80, status: 'Ordered', panels: [{ id: 1, position: 'A' }, { id: 2, position: 'B' }] }] };
eq('bifold panels 1/3 x 6/8 (15 x 80)', R.matchSlip({ lines: [{ ordered: 2, invoiced: 2, description: 'Door 1-3/8 x 1/3 x 6/8 Flush' }] }, bf, {}).lines[0].picks.length, 2);
eq('bifold set 2/6 x 6/8 is two panels? (one line, ordered 1 -> 1 panel)', R.matchSlip({ lines: [{ ordered: 1, invoiced: 1, description: 'Bifold 1-3/8 x 2/6 x 6/8 Flush' }] }, bf, {}).lines[0].picks.length, 1);

// text read on the phone (Tesseract page mode 6) from Andrew's slip, exactly as it came out
const OCR = `0 519.2109999  5 info                 >                                                   Date       Packing Slip #
@        oorandtrim. com   923s Union Street         ON N38 2Y3          3 ; mL         2026-07-10         32161
Job Tag                                                            P.O. No.
CDC MUKHOPADHYAYA 1110
Ordered                                                          Description                                                         invoiced
1                    Door 1-3/8 x 2/2 x 8/0 1-Panel Primed Shaker #8401                                             1
6                    Door 1-3/8 x 2/4 x 8/0 1-Panel Primed Shaker #8401                                              6
3                     Door 1-3/8 x 2/6 x 8/0 1-Panel Primed Shaker #8401                                                3
8                    Door 1-3/8 x 2/8 x 8/0 1-Panel Primed Shaker #8401                                              8
1                     Door 1-3/8 x 2/10 x 8/0 1-Panel Primed Shaker #8401                                             1
2

Door 1-3/8 x 3/0 x 8/0 1 -Panel Primed Shaker #8401
HST (ON) on sales`;
const t = R.parseText(OCR, orders);
eq('text: P.O.', t.po, 'CDC MUKHOPADHYAYA 1110');
eq('text: slip number and date', [t.slip_no, t.slip_date], ['32161', '2026-07-10']);
eq('text: 6 door lines', t.lines.length, 6);
eq('text: first line', [t.lines[0].ordered, t.lines[0].invoiced, t.lines[0].description], [1, 1, 'Door 1-3/8 x 2/2 x 8/0 1-Panel Primed Shaker #8401']);
eq('text: 2/10 line', [t.lines[4].ordered, t.lines[4].invoiced], [1, 1]);
eq('text: broken last line is kept, marked unsure', [t.lines[5].ordered, t.lines[5].unsure, R.parseDesc(t.lines[5].description).w], [null, true, 36]);
eq('text: back order row', R.parseText('3     Door 1-3/8 x 2/6 x 8/0 1-Panel Primed Shaker #8401     2', orders).lines[0].invoiced, 2);
console.log(bad ? `${bad} FAILED` : 'all passed');
process.exit(bad ? 1 : 0);
