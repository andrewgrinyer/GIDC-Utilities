// Door size reading on supplier paperwork (Elmira confirmations and packing slips).
// Andrew 22 Dec 2026: "2/2" means 2 feet 2 inches = 26", never a fraction.
// Run: node tests/door-sizes.test.js [path to match.js]
const assert = require('assert');
const path = require('path');
const M = require(process.argv[2] || path.join(__dirname, '..', 'tools-site', 'receiving', 'match.js'));
let n = 0;
function size(desc, w, h, thick) {
  const p = M.parseDesc(desc);
  assert.strictEqual(p.w, w, desc + ' width ' + p.w);
  assert.strictEqual(p.h, h, desc + ' height ' + p.h);
  if (thick !== undefined) assert.strictEqual(p.thick, thick, desc + ' thickness ' + p.thick);
  assert.ok(p.door, desc + ' should read as a door');
  n++;
}
// feet/inches, never fractions
size('Door 1-3/8 x 2/2 x 6/8 3-Panel Equal Primed Shaker #8433 Diffused White Laminate Glass (DWL)', 26, 80, 1.375);
size('Door 1-3/8 x 2/10 x 6/8 Flush', 34, 80, 1.375);
size('Door 1-3/8 x 1/6 x 6/8 Flush', 18, 80, 1.375);
size('Door 1-3/8 x 2/4 x 8/0 1-Panel Primed Shaker #8401', 28, 96, 1.375);
size('Door 1-3/8 x 3/0 x 7/0 Flush', 36, 84, 1.375);
size('Door 1-3/8 x 1/2 x 6/8 Flush', 14, 80, 1.375);   // 1/2 = 1'2", not half an inch
size('Door 2/6 x 6/8 Flush', 30, 80);                   // no thickness given
// inches with inch marks (Elmira 36033 and the CDC Sheehy slip)
size('Door 1-3/8 x 28" x 80" Rosario (Smooth) Hollow Core', 28, 80, 1.375);
size('Door 1-3/8 x 30" x 80" Rosario (Smooth) Hollow Core', 30, 80, 1.375);
size('Door 1-3/8 x 26" x 80" Flush', 26, 80, 1.375);
// the thickness stays a fraction
assert.strictEqual(M.parseDesc('Door 1-3/4 x 2/8 x 6/8 Flush').thick, 1.75); n++;
console.log('door sizes: ' + n + ' checks passed');
