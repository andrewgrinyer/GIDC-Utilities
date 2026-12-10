// Copies the GIDC Quotation Utility's size entry (measurement-app/index.html)
// into the Final Measure app (final-measure/index.html), so the tech enters
// sizes exactly the way the rep does: the red "Tap to enter" boxes, the size
// picker (whole inches then eighths on a phone, both at once on a tablet) and
// Manual entry's big number pad.
//
// Andrew, 10 Dec 2026: "the same door size entry system needs to be used for
// the final measure app as we use for the quotation measurement app". Not a
// lookalike: the code itself is copied, between the SIZE PAD markers, with
// only the few lines that reach into the measurement app's job swapped for
// Final Measure's (listed in SWAPS below, each must match exactly once).
// Run it again whenever the Quotation Utility's size entry changes:
//
//   node scripts/port-size-pad.js
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..');
const SRC = path.join(ROOT, 'measurement-app', 'index.html');
const DST = path.join(ROOT, 'final-measure', 'index.html');
const src = fs.readFileSync(SRC, 'utf8');
let dst = fs.readFileSync(DST, 'utf8');

function cut(text, from, to, what){
  const a = text.indexOf(from);
  if(a < 0) throw new Error(what + ': start not found: ' + from);
  const b = text.indexOf(to, a);
  if(b < 0) throw new Error(what + ': end not found: ' + to);
  return text.slice(a, b + to.length);
}

// the styles: the boxes, the number pad and the picker
let css = cut(src, '.chip, .padbox{touch-action:manipulation}', '.pk-back{justify-content:center;min-height:50px}', 'css');
// the code: the inch formatter, then the pad and picker with their keys
let js = cut(src, 'function sizeText(v){', '\n}\n', 'sizeText') + '\n' +
  cut(src, 'let pad = null;', "  else if(e.key === 'Escape') padKey('cancel');\n  else return;\n  e.preventDefault();\n});", 'pad');

const SWAPS = [
  // the opening on the pad is Final Measure's door, not a measurement job's opening
  ["  const op = state.job.openings.find(o => o.id === pad.opId);", "  const op = padOp();"],
  ["    const job = state.job, op = job && job.openings.find(o => o.id === pad.opId);", "    const job = null, op = padOp();"],
];
SWAPS.forEach(([a, b]) => {
  const n = js.split(a).length - 1;
  if(n !== 1) throw new Error('expected one of: ' + a + ' (found ' + n + ')');
  js = js.replace(a, b);
});

const block = (open, close, body) => open + '\n' + body + '\n' + close;
const CSS_OPEN = '/* SIZE PAD STYLE START: copied from the GIDC Quotation Utility by scripts/port-size-pad.js. Do not edit here. */';
const CSS_CLOSE = '/* SIZE PAD STYLE END */';
const JS_OPEN = '/* SIZE PAD CODE START: copied from the GIDC Quotation Utility by scripts/port-size-pad.js. Do not edit here. */';
const JS_CLOSE = '/* SIZE PAD CODE END */';
function put(text, marker, body, open, close){
  const a = text.indexOf(open), b = text.indexOf(close, a);
  const at = text.indexOf(marker);
  if(a >= 0 && b > a) return text.slice(0, a) + block(open, close, body) + text.slice(b + close.length);
  if(at < 0) throw new Error('place marker not found: ' + marker);
  return text.slice(0, at) + block(open, close, body) + '\n' + text.slice(at);
}
// css goes just before </style>, the code just before the Final Measure adapter
dst = put(dst, '</style>', css, CSS_OPEN, CSS_CLOSE);
const cssEnd = dst.indexOf(CSS_CLOSE);
if(dst.indexOf('</style>', cssEnd) < 0) throw new Error('css landed outside the style block');
dst = put(dst, '/* SIZE PAD ADAPTER', js, JS_OPEN, JS_CLOSE);
fs.writeFileSync(DST, dst);
console.log('copied ' + css.split('\n').length + ' lines of style and ' + js.split('\n').length + ' lines of code into ' + path.relative(ROOT, DST));
