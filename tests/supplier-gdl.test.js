// node tests/supplier-gdl.test.js : the Concept SGA (GDL) Need By and colour rules
const assert = require('assert');
global.GidcSup = require('../tools-site/supplier/sup-core.js');
const G = require('../tools-site/supplier/sup-gdl.js');
const set = { need_days: 5 };
let n = 0; const ok = (c, m) => { assert.ok(c, m); n++; };
// Need By
ok(G.needOf({ install: '2027-01-15', paint: '2027-01-07' }, set).date === '2027-01-08', 'install wins: 5 working days before Fri 1/15 = Fri 1/8');
ok(G.needOf({ install: null, paint: '2027-01-07' }, set).date === '2027-01-07', 'no install: the paint date');
ok(G.needOf({}, set, '2027-01-20').from === 'typed', 'GDL only: typed');
ok(G.needOf({}, set, null).date === null, 'nothing: must be entered');
// colours, today 12/22/2026
const t = '2026-12-22';
ok(G.statusOf({ promised: '2026-12-15', need: '2027-01-06', today: t }).c === 'r', 'Steffan: delivery 12/15 passed, red');
ok(/Delivery Passed 7 Days Ago/.test(G.statusOf({ promised: '2026-12-15', need: '2027-01-06', today: t }).why), 'says how long ago');
ok(G.statusOf({ promised: '2027-01-13', need: null, today: t }).c === 'y', 'Guma: no Need By yet, yellow');
ok(G.statusOf({ promised: '2027-01-13', need: '2027-01-20', today: t }).c === 'g', 'on time, green');
ok(G.statusOf({ promised: '2027-01-13', need: '2027-01-08', today: t }).c === 'r', 'arrives after Need By, red');
ok(G.statusOf({ promised: '2026-12-15', need: '2027-01-06', today: t, received: true }).c === 'b', 'received');
ok(G.statusOf({ promised: '2026-12-15', shipping: 'Shipped', need: '2027-01-06', today: t }).c === 'g', 'shipped before Need By, green');
ok(G.statusOf({ promised: '2026-12-15', shipping: 'Shipped', need: '2026-12-21', today: t }).c === 'r', 'shipped but Need By passed, red');
ok(G.statusOf({ promised: 'TBD', need: '2027-01-06', today: t }).c === 'y', 'TBD before Need By, yellow');
ok(G.statusOf({ promised: null, need: '2026-12-21', today: t }).c === 'r', 'no date and Need By passed, red');
ok(/^Partial Shipped/.test(G.statusOf({ promised: '2027-01-13', shipping: 'Partial Shipped', need: '2027-01-20', today: t }).why), 'partial shown');
console.log(n + ' PASS');
