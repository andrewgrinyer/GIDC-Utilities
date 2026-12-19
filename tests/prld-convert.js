// PRLD <-> XML converter (tools-site/prld), against the six real Proliner pairs in tests/fixtures/prld.
//   node tests/prld-convert.js
// 1. every PRLD is read completely and written back byte for byte (each block, uncompressed)
// 2. PRLD -> XML is byte for byte the XML Factory Door Pro exported
// 3. XML -> PRLD -> XML gives back the same XML, and the PRLD reads cleanly
// 4. a preset XML with no measurements makes a PRLD (doors, settings, no shapes)
// 5. the made PRLD holds one Pointer pen per door, as the Proliner writes it (no stray copies)
const fs = require('fs'), path = require('path'), zlib = require('zlib');
const P = path.join(__dirname, '..', 'tools-site', 'prld');
const C = require(path.join(P, 'prld-codec.js'));
const V = require(path.join(P, 'prld-convert.js'));
const FIX = path.join(__dirname, 'fixtures', 'prld');
let fails = 0;
const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + String(got).slice(0, 400))); if (!ok) fails++; };
const firstDiff = (a, b) => { const x = a.split('\n'), y = b.split('\n'); for (let i = 0; i < Math.max(x.length, y.length); i++) if (x[i] !== y[i]) return 'line ' + (i + 1) + ': ' + JSON.stringify(x[i]) + ' vs ' + JSON.stringify(y[i]); return ''; };
function countPens(file) {
  const doc = C.read(zlib.inflateSync(C.splitFile(file)[1]));
  let n = 0; const seen = new Set(), st = [doc.root];
  while (st.length) { const x = st.pop(); if (!x || typeof x !== 'object' || seen.has(x)) continue; seen.add(x);
    if (x instanceof C.Arr) { st.push(...x.items); continue; } if (!(x instanceof C.Obj)) continue;
    if (x.cls.endsWith('.MsrPen') && x.v.ObjName && x.v.ObjName.t === 'Pointer') n++; st.push(...Object.values(x.v)); }
  return { pens: n, doors: doc.root.v.OpeningLst.items.length };
}
(async () => {
  const names = fs.readdirSync(FIX).filter(f => f.endsWith('.prld')).map(f => f.slice(0, -5));
  for (const n of names) {
    const prld = fs.readFileSync(path.join(FIX, n + '.prld'));
    const xml = fs.readFileSync(path.join(FIX, n + '.xml'), 'utf8');
    const blocks = C.splitFile(prld).map(b => zlib.inflateSync(b));
    check(n + ': PRLD read and written back byte for byte', blocks.every(b => Buffer.from(C.write(C.read(b))).equals(b)), 'differs');
    const out = await V.prldToXml(prld);
    check(n + ': PRLD to XML equals the Factory Door Pro XML', out.xml === xml, firstDiff(out.xml, xml));
    const made = await V.xmlToPrld(xml);
    const back = await V.prldToXml(made);
    check(n + ': XML to PRLD and back gives the same XML', back.xml === xml, firstDiff(back.xml, xml));
    const pc = countPens(Buffer.from(made));
    check(n + ': one Pointer pen per door in the made PRLD', pc.pens === pc.doors, JSON.stringify(pc));
  }
  for (const f of ['1-test-preset-SMITH-from-order.xml', '11-SMITH-12-WHOLE-ORDER.xml']) {
    const src = path.join(__dirname, 'fixtures', 'prld', 'presets', f);
    if (!fs.existsSync(src)) continue;
    const xml = fs.readFileSync(src, 'utf8');
    const made = await V.xmlToPrld(xml);
    const back = await V.prldToXml(made);
    const doorsIn = (xml.match(/<Measurement /g) || []).length;
    check(f + ': preset makes a PRLD with every door', (back.xml.match(/<Measurement /g) || []).length === doorsIn, back.xml.slice(0, 300));
    check(f + ': no measurement shapes in a preset', !/<MeasurementData/.test(back.xml), 'has MeasurementData');
    for (const t of ['Handing', 'SwingDirection', 'Style']) {
      const a = [...xml.matchAll(new RegExp('<' + t + '>([^<]*)<', 'g'))].map(m => m[1]).join(','), b = [...back.xml.matchAll(new RegExp('<' + t + '>([^<]*)<', 'g'))].map(m => m[1]).join(',');
      check(f + ': ' + t + ' carried', a === b, a + ' vs ' + b);
    }
  }
  // 19 Dec, Wendland door 2: a single whose lock is not measured (lock None). Factory Door Pro writes <Measure>No</Measure> in <Locks>.
  {
    const kx = fs.readFileSync(path.join(FIX, 'KOPPENWALLER_1880.xml'), 'utf8').replace(/(<Locks>[\s\S]*?)<Measure>Yes<\/Measure>/, '$1<Measure>No</Measure>');
    const back = await V.prldToXml(await V.xmlToPrld(kx));
    check('lock not measured: <Measure>No</Measure> kept in <Locks>, rest identical', /<Locks>[\s\S]*?<Measure>No<\/Measure>[\s\S]*?<\/Locks>/.test(back.xml) && back.xml === kx, back.xml.length + ' vs ' + kx.length);
  }
  console.log(fails ? fails + ' FAILED' : 'ALL PASS');
  process.exit(fails ? 1 : 0);
})();
