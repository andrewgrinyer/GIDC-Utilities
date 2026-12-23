// Copies the pick lists Final Measure shares with the GIDC Quotation Utility
// (handle type, handle style, hardware finish, paint colour) from
// measurement-app/index.html into final-measure/index.html, so a colour or
// handle offered at the final measure is always one the Quotation Utility
// sells (Andrew, 10 Dec 2026). Run again when those lists change:
//   node scripts/port-lists.js
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..');
const qu = fs.readFileSync(path.join(ROOT, 'measurement-app', 'index.html'), 'utf8');
const m = /^const LISTS = (\{.*\});$/m.exec(qu); if(!m) throw new Error('LISTS not found in the Quotation Utility');
const L = JSON.parse(m[1]);
const keep = {}; ['handleType', 'handleStyle', 'hwColour', 'paintColour'].forEach(k => { if(!L[k]) throw new Error('no list ' + k); keep[k] = L[k]; });
const DST = path.join(ROOT, 'final-measure', 'index.html');
let fm = fs.readFileSync(DST, 'utf8');
const re = /^const LISTS = \{.*\};$/m; if(!re.test(fm)) throw new Error('LISTS line not found in Final Measure');
fm = fm.replace(re, () => 'const LISTS = ' + JSON.stringify(keep) + ';');
fs.writeFileSync(DST, fm);
console.log('copied ' + Object.keys(keep).map(k => k + ' (' + keep[k].length + ')').join(', ') + ' into final-measure/index.html');
