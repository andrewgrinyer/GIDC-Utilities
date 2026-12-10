// Copies the Proliner file writer (scripts/proliner-preset.js, between the
// PROLINER STOCK markers) into the Final Measure app, wrapped so its names
// never meet the app's own. Andrew, 10 Dec 2026: a button on Final Measure
// picks the Proliner library and downloads the XML. Run again whenever the
// writer changes:   node scripts/port-proliner.js
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..');
const src = fs.readFileSync(path.join(ROOT, 'scripts', 'proliner-preset.js'), 'utf8');
// where it goes in each app: before this line, the first time
const TARGETS = [['final-measure/index.html', '/* SIZE PAD ADAPTER'],
                 ['measurement-app/index.html', 'function portalLines(job){']];   // the GIDC Quotation Utility, 2.99.3
const A = src.indexOf('/* PROLINER STOCK START'), B = src.indexOf('/* PROLINER STOCK END */');
if(A < 0 || B < 0) throw new Error('markers not found in proliner-preset.js');
const body = src.slice(A, B);
const OPEN = '/* PROLINER FILE START: copied by scripts/port-proliner.js. Do not edit here. */';
const CLOSE = '/* PROLINER FILE END */';
const block = OPEN + '\nconst PROLINER = (() => {\n' + body + 'return {stockPreset, stockName, isSwing};\n})();\n' + CLOSE;
TARGETS.forEach(([file, place]) => {
  const DST = path.join(ROOT, file);
  let dst = fs.readFileSync(DST, 'utf8');
  const a = dst.indexOf(OPEN), b = dst.indexOf(CLOSE);
  if(a >= 0 && b > a) dst = dst.slice(0, a) + block + dst.slice(b + CLOSE.length);
  else { const at = dst.indexOf(place); if(at < 0) throw new Error('place not found in ' + file); dst = dst.slice(0, at) + block + '\n' + dst.slice(at); }
  fs.writeFileSync(DST, dst);
  console.log('copied the Proliner writer (' + body.split('\n').length + ' lines) into ' + file);
});
