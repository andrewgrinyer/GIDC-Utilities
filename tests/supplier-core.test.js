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
eq('shaker or glass door with no core stated is not flagged (all solid)', [m.level, m.rows[2].notes], ['ok', []]);
{ const mo = S.compare([{opening: 1, style: 'Rosario', w: 28, h: 80, core: 'HC', qty: 2}], [{qty: 2, w: 28, h: 80, core: '', desc: 'Door 1-3/8 x 28 x 80 Rosario (Smooth)'}]);
  eq('molded door with no core stated is still flagged', [mo.level, mo.rows[0].notes], ['warn', ['Core Not Stated (We Ordered Hollow)']]);
  const sh = S.compare([{opening: 1, style: '1 Panel True Shaker', w: 30, h: 80, core: 'SC', qty: 1}], [{qty: 1, w: 30, h: 80, core: 'HC', desc: 'Door 30 x 80 1-Panel Shaker Hollow Core'}]);
  eq('shaker said hollow on the confirmation is still Core Differs', sh.rows[0].notes, ['Core Differs']); }
const m2 = S.compare(acc, c.lines.slice(0, 2));
eq('a missing line is a problem', [m2.level, m2.rows[2].notes], ['bad', ['Not On The Confirmation']]);
// the copies on the dealer portal site are the same files
eq('portal supplier-core.js is the same file', fs.readFileSync(R('dealer-portal/supplier-core.js'), 'utf8') === fs.readFileSync(R('tools-site/supplier/sup-core.js'), 'utf8'), true);
eq('portal supplier-match.js is the same file', fs.readFileSync(R('dealer-portal/supplier-match.js'), 'utf8') === fs.readFileSync(R('tools-site/receiving/match.js'), 'utf8'), true);
// Andrew 22 Dec: missed dates are hashed, no confirmation red is not
const full = (promised, cut, extra) => S.statusOf(Object.assign({promised, cut, today: T, hasSalesOrder: true}, extra || {}), SET);
eq('arrives on the cut = missed (hash)', !!full('2027-01-11', '2027-01-11').miss, true);
eq('arrives after the cut = missed (hash)', !!full('2027-01-12', '2027-01-11').miss, true);
eq('no confirmation, cut soon = red but not hashed', [S.statusOf({promised: null, cut: '2027-01-05', today: T, hasSalesOrder: false}, SET).c, !!S.statusOf({promised: null, cut: '2027-01-05', today: T, hasSalesOrder: false}, SET).miss], ['r', false]);
eq('on track = not hashed', !!full('2027-01-07', '2027-01-11').miss, false);
eq('received = not hashed', !!full('2027-01-12', '2027-01-11', {received: true}).miss, false);
// Andrew 22 Dec: the same doors are one line (real CLE RICKLES 27, 14 lines -> 4)
const rick = [[30,'Single Swing',1],[24,'Single Swing',1],[20,'Single Swing',1],[24,'Single Swing',1],[24,'Single Swing',1],[24,'Single Swing',1],[30,'Single Swing',1],
  [24,'Single Swing',1],[20,'Single Swing',1],[30,'Single Swing',1],[24,'Single Swing',1],[28,'Single Swing',1],[30,'Single Swing',1],[30,'ByPass',2]]
  .map((x, i) => ({opening: String(i + 1), w: x[0], h: 80, core: 'HC', style: 'Aberdeen', thick: '1 3/8 "', type: x[1], qty: x[2]}));
const gr = S.groupLines(rick);
eq('Rickles groups to 4 lines', gr.map(g => [g.w, g.qty, g.type]), [[30, 6, 'Single Swing, ByPass'], [24, 6, 'Single Swing'], [20, 2, 'Single Swing'], [28, 1, 'Single Swing']]);
eq('grouped total = 15 doors', gr.reduce((n, g) => n + g.qty, 0), 15);
eq('different core never merges', S.groupLines([{w: 30, h: 80, core: 'HC', style: 'A', qty: 1}, {w: 30, h: 80, core: 'SC', style: 'A', qty: 1}]).length, 2);
eq('different style never merges', S.groupLines([{w: 30, h: 80, core: 'HC', style: '3 Lite Privacy', qty: 1}, {w: 30, h: 80, core: 'HC', style: '3 Lite Clear', qty: 1}]).length, 2);
eq('different thickness never merges', S.groupLines([{w: 30, h: 80, core: 'SC', style: '', thick: '1 3/4 "', qty: 1}, {w: 30, h: 80, core: 'SC', style: '', thick: '1 3/8 "', qty: 1}]).length, 2);
eq('lines with no size never merge', S.groupLines([{w: 0, h: 0, core: 'SC', qty: 1}, {w: 0, h: 0, core: 'SC', qty: 1}]).length, 2);
eq('supplies: same item and unit add up', S.groupItems([{supplier_item: 'DS11', unit: 'piece', qty: 40}, {supplier_item: 'ds11 ', unit: 'piece', qty: 10}, {supplier_item: 'DS11', unit: 'box', qty: 1}]).map(g => [g.qty, g.unit]), [[50, 'piece'], [1, 'box']]);

// Andrew 22 Dec: a confirmation saved with no date is flagged Date Missing, never green
const dm = cut => S.statusOf({promised: null, cut, today: T, hasSalesOrder: true, dateMissing: true}, SET);
eq('date missing, cut far off = yellow Date Missing', [dm('2027-02-15').c, dm('2027-02-15').why], ['y', 'Date Missing']);
eq('date missing, cut in 14 days = red', [dm('2027-01-05').c, !!dm('2027-01-05').miss], ['r', false]);
eq('date missing, cut passed = red hash', [dm('2026-12-21').c, !!dm('2026-12-21').miss], ['r', true]);
eq('a date entered clears Date Missing', S.statusOf({promised: '2027-01-07', cut: '2027-01-11', today: T, hasSalesOrder: true, dateMissing: false}, SET).why, 'On Track');

// Andrew 22 Dec: shipped is not received
const sh = (shipping, cut, extra) => S.statusOf(Object.assign({promised: '2027-01-07', cut, shipping, today: T, hasSalesOrder: true}, extra || {}), SET);
eq('shipped, cut ahead = green Shipped', [sh('Shipped', '2027-01-11').c, sh('Shipped', '2027-01-11').why], ['g', 'Shipped']);
eq('shipped but not here by the cut = red hash', [sh('Shipped', '2026-12-21').c, !!sh('Shipped', '2026-12-21').miss], ['r', true]);
eq('partial follows the back ordered date', [sh('Partial Shipped', '2027-01-11', {promised: '2027-01-12'}).c, sh('Partial Shipped', '2027-01-11', {promised: '2027-01-12'}).why], ['r', 'Partial Shipped, Misses Cut Date']);
eq('partly received shows counts', sh('On Track', '2027-01-11', {recDoors: 8, doors: 15}).why, 'Partly Received 8 Of 15, On Track');

// the confirming pop up file is shared: the tools copy and the portal copy must match
{
  const fs = require('fs'), path = require('path');
  const a = fs.readFileSync(path.join(__dirname, '../tools-site/supplier/sup-done.js'), 'utf8');
  const b = fs.readFileSync(path.join(__dirname, '../dealer-portal/supplier-done.js'), 'utf8');
  if (a !== b) throw new Error('sup-done.js and supplier-done.js differ');
  console.log('PASS pop up copies match');
}
// Handle orders (22 Dec 2026): due by the Cut Date; no Cut Date is never On Track
{
  const Hd = require('../tools-site/supplier/sup-handles.js');
  const fsh = require('fs'), ph = require('path');
  if (fsh.readFileSync(ph.join(__dirname, '../tools-site/supplier/sup-handles.js'), 'utf8') !== fsh.readFileSync(ph.join(__dirname, '../dealer-portal/supplier-handles.js'), 'utf8'))
    throw new Error('sup-handles.js and supplier-handles.js differ');
  const T = '2026-12-22', st = o => Hd.statusOf(Object.assign({vendor: 'Cedar Shoppe', sent: true, today: T}, o));
  eq('handles: no vendor', st({vendor: ''}).why, 'Vendor Not Chosen');
  eq('handles: not ordered', st({sent: false}).why, 'Not Ordered Yet');
  eq('handles: on time for the cut is green', st({promised: '2027-01-10', cut: '2027-01-12'}).c, 'g');
  eq('handles: arriving the cut day is green (by the cut date)', st({promised: '2027-01-12', cut: '2027-01-12'}).c, 'g');
  eq('handles: after the cut is red', st({promised: '2027-01-13', cut: '2027-01-12'}).c, 'r');
  eq('handles: a date but no cut date is never green', st({promised: '2027-01-13', cut: null}).c, 'y');
  eq('handles: no date and no cut date says so', st({cut: null}).why, 'No Date Yet, No Cut Date');
  eq('handles: no date, cut close is red', st({cut: '2026-12-30'}).c, 'r');
  eq('handles: no date, cut far is yellow', st({cut: '2027-02-20'}).c, 'y');
  eq('handles: shipped, cut passed, not received is red', st({shipping: 'Shipped', cut: '2026-12-21', promised: '2026-12-20'}).c, 'r');
  eq('handles: grouped lines', Hd.summary([{type: 'Passage', handle: 'Andover', finish: 'Matte Black', qty: 1, opening: '1'}, {type: 'Passage', handle: 'Andover', finish: 'Matte Black', qty: 1, opening: '2'}, {type: 'Privacy', handle: 'Andover', finish: 'Matte Black', qty: 1}]),
     ['2 x Passage Andover Matte Black', '1 x Privacy Andover Matte Black']);
}
// search bar and filters (shared file, two copies must match)
{
  const fs = require('fs'), path = require('path');
  const a = fs.readFileSync(path.join(__dirname, '../tools-site/supplier/sup-filter.js'), 'utf8');
  eq('filter copies match', a, fs.readFileSync(path.join(__dirname, '../dealer-portal/supplier-filter.js'), 'utf8'));
  const G = require('../tools-site/supplier/sup-filter.js');
  const F = G.state(), row = {text: ['CDC JACOBS 9405', '36033', '5295'], keys: ['track', 'ready'], date: '2027-01-05', group: 'CDC'};
  eq('empty filter shows all', G.match(F, row), true);
  F.q = 'jacobs 9405'; eq('words in any field', G.match(F, row), true);
  F.q = 'jacobs 12'; eq('every word must be found', G.match(F, row), false);
  F.q = ''; F.st = {miss: true}; eq('status not picked hides', G.match(F, row), false);
  F.st = {miss: true, ready: true}; eq('any picked status shows', G.match(F, row), true);
  F.st = {}; F.from = '2027-01-06'; eq('cut before the range hides', G.match(F, row), false);
  F.from = ''; F.to = '2027-01-05'; eq('cut on the last day shows', G.match(F, row), true);
  F.to = ''; F.group = 'GRINYER'; eq('dealer order hidden under Grinyer', G.match(F, row), false);
  const codes = G.dealerCodes(['CDC A 1', 'CDC B 2', 'SFD C 3', 'SFD D 4', 'DEL BONO 12', 'LAFLEUR 1673']);
  eq('dealer codes need two P.O.s', codes, ['CDC', 'SFD']);
  eq('Grinyer order has no code', [G.groupOf('LAFLEUR 1673', codes), G.groupOf('DEL BONO 12', codes), G.groupOf('CDC JACOBS 9405', codes)], ['GRINYER', 'GRINYER', 'CDC']);
}
function dval(d){ return d ? (d.value || d.value_text || '') : ''; }
// dates for some doors (Andrew 22 Dec): the latest door date drives the order
{
  const g = [{key: 'A'}, {key: 'B'}];
  const d1 = {value: '2027-01-20', status: 'approved'}, d2 = {value: '2027-02-10', doors: ['B'], status: 'pending'}, d3 = {value: '2027-01-25', status: 'approved'};
  eq('one door later: the order takes the later date and is split', [S.doorDates([d1, d2], g).date.value, S.doorDates([d1, d2], g).split], ['2027-02-10', true]);
  eq('a later all doors date ends the split', [S.doorDates([d1, d2, d3], g).date.value, S.doorDates([d1, d2, d3], g).split], ['2027-01-25', false]);
  eq('one door earlier: the order keeps the later date', S.doorDates([d1, {value: '2027-01-10', doors: ['A']}], g).date.value, '2027-01-20');
  eq('no lines: the last date', S.doorDates([d1, d2], []).date.value, '2027-02-10');
  eq('TBD on one door makes the order TBD', dval(S.doorDates([d1, {value_text: 'TBD', doors: ['A']}], g).date), 'TBD');
}
// every single door on its own (Andrew 22 Dec: "a field for each door")
{
  const ds = S.doorsOf([{opening: '3', style: 'Logan', w: 24, h: 80, qty: 1}, {opening: '4', style: 'Logan', w: 24, h: 80, qty: 3}]);
  eq('identical doors are never merged: 4 doors', ds.map(d => d.key), ['D3-1', 'D4-1', 'D4-2', 'D4-3']);
  eq('labels tell them apart', ds.map(d => d.label), ['Door 3', 'Door 4 (1 of 3)', 'Door 4 (2 of 3)', 'Door 4 (3 of 3)']);
  const dd = S.doorDates([{value: '2027-01-20'}, {value: '2027-02-03', doors: ['D4-2']}], ds);
  eq('one of three matching doors late: only it moves, the order takes its date', [dd.per['D4-1'].value, dd.per['D4-2'].value, dd.date.value, dd.split], ['2027-01-20', '2027-02-03', '2027-02-03', true]);
  const pd = S.doorDates([{value: '2027-01-20'}, {id: 9, status: 'pending', value: '2027-02-10', doors: ['D3-1', 'D4-3'], door_dates: {'D3-1': '2027-02-01', 'D4-3': '2027-02-10'}}], ds);
  eq('one save with a date per door: each door its own date, order takes the latest', [pd.per['D3-1'].value, pd.per['D4-1'].value, pd.per['D4-3'].value, pd.date.value, pd.date.id, pd.split], ['2027-02-01', '2027-01-20', '2027-02-10', '2027-02-10', 9, true]);
  const tb = S.doorDates([{value: '2027-01-20'}, {value_text: 'TBD', doors: ['D4-1'], door_dates: {'D4-1': 'TBD'}}], ds);
  eq('a door set to TBD makes the order TBD', [S.dateValue(tb.per['D4-1']), S.dateValue(tb.date), S.dateValue(tb.per['D3-1'])], ['TBD', 'TBD', '2027-01-20']);
}
// the per door date list is shared by both pages
{
  const a = fs.readFileSync(path.join(__dirname, '../tools-site/supplier/sup-doors.js'), 'utf8');
  eq('door date list copies match', a, fs.readFileSync(path.join(__dirname, '../dealer-portal/supplier-doors.js'), 'utf8'));
  const D = require('../tools-site/supplier/sup-doors.js');
  const h = D.html({doors: S.doorsOf([{opening: '4', style: 'Logan', w: 24, h: 80, qty: 2}]), per: {'D4-1': {value: '2027-01-20'}, 'D4-2': {value_text: 'TBD'}}});
  eq('every door has its own date box, filled with its date now', [(h.match(/class="gdd-d"/g) || []).length, /value="2027-01-20"/.test(h), /<option selected>TBD<\/option>/.test(h)], [2, true, true]);
}
console.log(fail ? fail + ' FAILED' : 'ALL PASSED'); process.exit(fail ? 1 : 0);
