global.window = global; require('/home/user/gidc-utilities/tools-site/cutting/drawings.js'); const D = window.GidcDrawings; const fs = require('fs');
const base = { project: 'Smith, John', job: '5301', cutDate: 'Mon 21 Dec', location: 'Primary Bedroom Closet', blank: 'Shaker 30 x 80 HC' };
const a = D.bypass(Object.assign({}, base, { doorName: '4  Bypass 2 doors', banner: 'BYPASS  ·  HOLLOW CORE  ·  1 3/8"  ·  SHAKER', doors: 2, panelW: 30.5, height: 79.25, finger: 'Round',
  trim: { valance: 60, valanceH: 3.5, valanceT: 0.5, valanceName: 'Small valance', valanceNote: 'opening 83" high or less', bumpL: 80.25, bumpR: 80.125, strip: 60, stripSize: '1/2" thick' } }));
const c = D.bypass(Object.assign({}, base, { doorName: '7  Bypass 3 doors', banner: 'BYPASS  ·  SOLID CORE  ·  1 3/8"  ·  SHAKER', doors: 3, panelW: 32.5, height: 83.25, finger: null,
  trim: { valance: 94, valanceH: 5.5, valanceT: 0.5, valanceName: 'Large valance', valanceNote: 'opening over 83" high', bumpL: 84.5, bumpR: 84.625 } }));
fs.writeFileSync('/tmp/mock/a.html', '<html><body style="margin:0">' + a + '</body></html>');
fs.writeFileSync('/tmp/mock/c.html', '<html><body style="margin:0">' + c + '</body></html>');
const o = D.bypass(Object.assign({}, base, { doorName: '9  Bypass 2 doors', banner: 'BYPASS  ·  HOLLOW CORE  ·  1 3/8"  ·  SHAKER  ·  VALANCE BUILD DOWN', doors: 2, panelW: 36.5, height: 84, finger: null,
  trim: { valance: 72, valanceH: 7.25, valanceT: 0.5, valanceName: 'Oversize valance', valanceNote: 'Oversized Valance Build Down', buildDown: true, bumpL: 88.25, bumpR: 88.375 } }));
fs.writeFileSync('/tmp/mock/o.html', '<html><body style="margin:0">' + o + '</body></html>');
const bf = D.bifold(Object.assign({}, base, { doorName: '3  BiFold', banner: 'BIFOLD  ·  HOLLOW CORE  ·  1 3/8"  ·  SHAKER  ·  TOP MINI VALANCE', panels: 4, nominalW: 60, factoryW: 59, openingW: 59.5, height: 78.25, factoryH: 79, offH: 0.75, pins: ['A','D'],
  trim: { title: 'MINI VALANCE', valance: 59.5, valanceH: 1.25, valanceT: 0.4331, valanceTLabel: '11 mm', face: 'stop', valanceName: 'Door stop 11 mm x 1 1/4"', valanceNote: 'top mini valance, narrow part down' } }));
fs.writeFileSync('/tmp/mock/bf.html', '<html><body style="margin:0">' + bf + '</body></html>');
