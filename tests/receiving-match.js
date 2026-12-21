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

// GDL: a Concept SGA slip (photo docs/receiving-mockup/gdl-slip.jpg, read by Tesseract on a page like the phone's)
const GOCR = require('fs').readFileSync(require('path').join(__dirname, '..', 'docs', 'receiving-mockup', 'gdl-slip-ocr.txt'), 'utf8');
const G = (id, op, w, h, n, extra) => ({ id, opening: String(op), product: 3, type_id: 4, type: 'ByPass', open_w: w, open_h: h, order_w: w, order_h: h - 0.125, status: 'Order Pending',
  panels: Array.from({ length: n }, (_, k) => ({ id: id * 10 + k, position: 'ABCD'[k] })), ...extra });
const gOrders = [{ access_order_id: 4952, order_no: '4950', last_name: 'Shams', first_name: 'Cimi', address1: '77 Birdstone Crescent,', sales_date: '2026-09-01',
  lines: [G(1, 1, 42.75, 80.25, 2), G(2, 2, 43.625, 80.375, 2), G(3, 3, 42.75, 80.25, 2, { status: 'Received' }),
          { id: 4, opening: '4', product: 1, type_id: 4, type: 'ByPass', order_w: 42.75, order_h: 80.25, status: 'Ordered', panels: [{ id: 40, position: 'A' }] }] },
  { access_order_id: 77, order_no: '77', last_name: 'Shamsi', first_name: 'Ali', address1: '9 Elm St', lines: [] },
  { access_order_id: 78, order_no: '78', last_name: 'CDC Shams', first_name: '12', address1: '', lines: [] }];
const g = R.parseText(GOCR, gOrders);
eq('gdl: supplier, slip, date', [g.supplier, g.slip_no, g.slip_date], ['Concept SGA', '518935', '2026-09-09']);
eq('gdl: P.O. from Customer Order', g.po, 'SHAMS 77');
eq('gdl: two set lines, 1 each', g.lines.map(l => [l.ordered, l.gdl, R.parseDesc(l.description).w, R.parseDesc(l.description).h]), [[1, true, 42.75, 80.25], [1, true, 43.625, 80.375]]);
eq('gdl: order found first', R.findOrders(g.po, gOrders).list[0].order.order_no, '4950');
const gm = R.matchSlip(g, gOrders[0], {});
eq('gdl: each set takes every door of its line, never the received line 3 or the interior door', R.decisions(gm), { panels: [10, 11, 20, 21], back: [] });
eq('gdl: nothing short', gm.lines.map(x => x.short), [0, 0]);
eq('gdl: opening off by more than 1/2 does not match', R.matchSlip({ lines: [{ ordered: 1, invoiced: 1, description: 'SLID OPENING; 44 1/2 X 80 1/4"' }] }, gOrders[0], {}).lines[0].short, 1);
eq('gdl: qty read clearly as 2.', R.parseText('CONCEPT SGA\n048513201W2200  48" X 80-1/2" 2P TRAD.(1026)   2.  EA\nSLID CLEAR MIR\nOPENING; 42 3/4" X 80 1/4"', gOrders).lines[0].ordered, 2);
eq('gdl: back ordered set stays', R.decisions(R.matchSlip({ lines: [{ ordered: 1, invoiced: 0, description: 'OPENING; 43 5/8" X 80 3/8"' }] }, gOrders[0], {})), { panels: [], back: [{ panel: 20, description: 'OPENING; 43 5/8" X 80 3/8"' }, { panel: 21, description: 'OPENING; 43 5/8" X 80 3/8"' }] });
eq('gdl: an Elmira slip never matches a GDL line', R.matchSlip({ lines: [{ ordered: 1, invoiced: 1, description: 'Door 1-3/8 x 3/6 x 6/8 Bypass' }] }, gOrders[0], {}).lines[0].picks.length, 0);
// the same slip where the Customer Order row did not read: found by the openings
const g2 = R.parseText(require('fs').readFileSync(require('path').join(__dirname, '..', 'docs', 'receiving-mockup', 'gdl-slip-ocr-no-po.txt'), 'utf8'), gOrders);
eq('gdl no P.O.: both sets still read', g2.lines.length, 2);
const bs = R.ordersBySizes(g2, gOrders.concat(orders), {});
eq('gdl no P.O.: order found by the openings, picked', [bs[0].order.order_no, bs[0].n, !!bs[0].auto], ['4950', 2, true]);
eq('elmira: sizes alone never auto pick a 1 line slip', !!(R.ordersBySizes({ lines: [{ ordered: 1, invoiced: 1, description: 'Door 1-3/8 x 2/4 x 8/0 Shaker' }] }, orders, {})[0] || {}).auto, false);
// Andrew 21 Dec: slip 35710, KENDALL 15. Lincoln Park sizes in inches with inch marks were dropped,
// and a margin mark hid one quantity. The text exactly as the phone's reader gave it.
const KEN = "[EIELMIRA                        ;    i\n[]\nIH                                 Packing Slip\njmj[DOOR+TRIMLTO\nDate         Packing Slip #\nES al\n05192109999 Info@elmiradoarandtrim.com                                                      <   \\                         2026-12-10           35710\n@ elmiradoorandtrim.com 2-35 Union Street, Elmira, ON N38 2Y3                         out\neh\nName / Address                                 :   To        4%    Ship To\n:              \u00a5                                            v                A                0              :\nGrinyer Interior Doors                           i) r        +   %             Grinyer Interior Doors & Closets\n1177 Franklin Blvd                                       tte                   1177 Franklin Blvd\nUnit6&7                           x          Unit6 &7\nCambridge, Ontario N1R 7W4                                                  Cambridge, Ontario N1R 7W4\nCanada                                                                              Shipping/Receiving @ Back Door\nJob Tag                                                      P.O. No.\nKENDALL 15\nOrdered                                                     Description                                                      Invoiced\n2                  Door 1-3/8 x 22\" x 80\" Lincoln Park Hollow Core                                              2\n2                   Door 1-3/8 x 24\" x 80\" Lincoln Park Hollow Core                                                 2\n2                 Door 1-3/8 x 28\" x 80\" Lincoln Park Hollow Core                                             2\n2                  Door 1-3/8 x 32\" x 80\" Lincoln Park Solid Core                                                 2\nNW o2                  Door 1-3/8 x 2/4 x 6/8 1-Panel Primed Shaker #8401 Diffused White                       2\nLaminate Glass (DWL)\n2                  Door 1-3/8 x 2/8 x 6/8 1-Panel Primed Shaker #8401 Diffused White                       2\nLaminate Glass (DWL)\nHST (ON) on sales\nThank-you for your Business!                                    Signature\ned Te se Ups Sri\nGST/HST No.             764329348\n";
const kr = R.parseText(KEN, []);
eq('KENDALL 15: slip and P.O.', [kr.slip_no, kr.slip_date, kr.po], ['35710', '2026-12-10', 'KENDALL 15']);
eq('KENDALL 15: all six lines, two each', kr.lines.map(l => { const d = R.parseDesc(l.description); return [l.ordered, l.invoiced, d.thick, d.w, d.h, !!l.unsure]; }),
  [22, 24, 28, 32, 28, 32].map(w => [2, 2, 1.375, w, 80, false]));
{ let pid = 500; const ko = { order_id: 1, lines: [22, 24, 28, 32, 28, 32].map((w, k) => ({ id: 50 + k, opening: String(k + 1), type_id: 1, type: 'Single Swing', thick: '1 3/8', order_w: w, order_h: 80, status: 'Ordered', panels: [{ id: pid++, position: 'A' }, { id: pid++, position: 'B' }] })) };
  const kd = R.decisions(R.matchSlip(kr, ko, {})); eq('KENDALL 15: 12 doors received, none back ordered', [new Set(kd.panels).size, kd.back.length], [12, 0]); }

console.log(bad ? `${bad} FAILED` : 'all passed');
process.exit(bad ? 1 : 0);
