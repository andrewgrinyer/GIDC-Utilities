// Final Measure 1.9: the astragal picked on a double goes into the Proliner file,
// 0 unless picked or not in that library's list.   node tests/proliner-astragal.js
const p = require('../scripts/proliner-preset.js'), fs = require('fs'), path = require('path');
const o = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'proliner-preset-order.json'), 'utf8'));
const d = o.form.rows.find(r => r.opening === '4');
let fails = 0; const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got))); if(!ok) fails++; };
const ast = x => (x.match(/<Astragal>([^<]*)/) || [])[1];
check('nothing picked: 0.0000 in both', ast(p.gidcPreset(o)) === '0.0000' && ast(p.stockPreset(o)) === '0.0000', [ast(p.gidcPreset(o)), ast(p.stockPreset(o))]);
d.final = {astragal: '0.1250'};
check('GIDC 5.0 takes 0.1250, the stock library has no 0.125 so 0', ast(p.gidcPreset(o)) === '0.1250' && ast(p.stockPreset(o)) === '0.0000', [ast(p.gidcPreset(o)), ast(p.stockPreset(o))]);
d.final = {astragal: '0.3750'};
check('0.3750 in both', ast(p.gidcPreset(o)) === '0.3750' && ast(p.stockPreset(o)) === '0.3750', null);
process.exit(fails ? 1 : 0);
