// Copies the Proliner file writer (scripts/proliner-preset.js, between the
// PROLINER STOCK markers) into the Final Measure app, wrapped so its names
// never meet the app's own. Andrew, 10 Dec 2026: a button on Final Measure
// picks the Proliner library and downloads the XML. Run again whenever the
// writer changes:   node scripts/port-proliner.js
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..');
const src = fs.readFileSync(path.join(ROOT, 'scripts', 'proliner-preset.js'), 'utf8');
const DST = path.join(ROOT, 'final-measure', 'index.html');
let dst = fs.readFileSync(DST, 'utf8');
const A = src.indexOf('/* PROLINER STOCK START'), B = src.indexOf('/* PROLINER STOCK END */');
if(A < 0 || B < 0) throw new Error('markers not found in proliner-preset.js');
const body = src.slice(A, B);
const OPEN = '/* PROLINER FILE START: copied by scripts/port-proliner.js. Do not edit here. */';
const CLOSE = '/* PROLINER FILE END */';
const block = OPEN + '\nconst PROLINER = (() => {\n' + body + 'return {stockPreset, gidcPreset, GIDC, gidcActiveDefault, lockHeight, LOCK_HEIGHTS, thick, thickOfType, inFile, stockName, isSwing, HINGE_SIZES: STOCK_HINGE_SIZES, HINGE_RADII: STOCK_HINGE_RADII, BACKSETS: STOCK_BACKSETS, ASTRAGALS: STOCK_ASTRAGALS, BACKSET: STOCK_BACKSET, FLOOR_REVEALS, FLOOR_REVEAL, LOCKS: STOCK_LOCKS, LOCK: STOCK_LOCK};\n})();\n' + CLOSE;
const a = dst.indexOf(OPEN), b = dst.indexOf(CLOSE);
if(a >= 0 && b > a) dst = dst.slice(0, a) + block + dst.slice(b + CLOSE.length);
else { const at = dst.indexOf('/* SIZE PAD ADAPTER'); if(at < 0) throw new Error('place not found'); dst = dst.slice(0, at) + block + '\n' + dst.slice(at); }
fs.writeFileSync(DST, dst);
console.log('copied the Proliner writer (' + body.split('\n').length + ' lines) into final-measure/index.html');
