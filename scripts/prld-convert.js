// Proliner PRLD <-> XML from the command line (Node 18 or newer).
//   node scripts/prld-convert.js "SMITH 12.prld"            writes SMITH 12.xml beside it
//   node scripts/prld-convert.js "SMITH 12.xml"             writes SMITH 12.prld beside it
//   node scripts/prld-convert.js -o C:\out a.prld b.xml     writes into C:\out
// A file that already exists is never overwritten unless --force is given.
const fs = require('fs'), path = require('path');
const V = require(path.join(__dirname, '..', 'tools-site', 'prld', 'prld-convert.js'));
(async () => {
  const args = process.argv.slice(2); let out = null, force = false; const files = [];
  for (let i = 0; i < args.length; i++) { if (args[i] === '-o') out = args[++i]; else if (args[i] === '--force') force = true; else files.push(args[i]); }
  if (!files.length) { console.log('usage: node scripts/prld-convert.js [-o folder] [--force] file.prld|file.xml ...'); process.exit(2); }
  let bad = 0;
  for (const f of files) {
    try {
      const ext = path.extname(f).toLowerCase();
      const dir = out || path.dirname(f), base = path.basename(f, path.extname(f));
      let target, data;
      if (ext === '.prld') { const r = await V.prldToXml(fs.readFileSync(f)); target = path.join(dir, base + '.xml'); data = r.xml; }
      else if (ext === '.xml') { data = Buffer.from(await V.xmlToPrld(fs.readFileSync(f, 'utf8'))); target = path.join(dir, base + '.prld'); }
      else throw new Error('not a .prld or .xml file');
      if (fs.existsSync(target) && !force) throw new Error(target + ' already exists (use --force to replace it)');
      fs.writeFileSync(target, data);
      console.log('OK   ' + f + '  ->  ' + target);
    } catch (e) { bad++; console.log('FAIL ' + f + ': ' + e.message); }
  }
  process.exit(bad ? 1 : 0);
})();
