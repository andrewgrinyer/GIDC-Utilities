#!/usr/bin/env node
// Copies shared/gidc-signin.js into every site, between its markers, so each
// page carries it (offline too) and there is one place to change it.
//   node scripts/port-signin.js          write the copies
//   node scripts/port-signin.js --check  fail if a copy is out of date
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..');
const OPEN = '/* GIDC SIGN IN START: copied from shared/gidc-signin.js by scripts/port-signin.js. Do not edit here. */';
const CLOSE = '/* GIDC SIGN IN END */';
const src = fs.readFileSync(path.join(ROOT, 'shared/gidc-signin.js'), 'utf8').trim();
if(src.includes('</script')) throw new Error('would close the page script');
let bad = 0;
for(const f of ['tools-site/gate.js', 'dealer-portal/index.html', 'dealer-portal/account.html', 'measurement-app/index.html', 'final-measure/index.html']){
  const p = path.join(ROOT, f), t = fs.readFileSync(p, 'utf8'), a = t.indexOf(OPEN), b = t.indexOf(CLOSE);
  if(a < 0 || b < a || t.indexOf(OPEN, a + 1) >= 0) throw new Error(f + ' has no markers');
  const n = t.slice(0, a) + OPEN + '\n' + src + '\n' + t.slice(b);
  if(n === t) continue;
  if(process.argv.includes('--check')){ console.log('OUT OF DATE ' + f); bad++; } else { fs.writeFileSync(p, n); console.log('wrote ' + f); }
}
process.exit(bad ? 1 : 0);
