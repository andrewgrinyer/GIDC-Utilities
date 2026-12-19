// Builds tools-site/prld/prld-templates.js from real Proliner files in tests/fixtures/prld.
// Run again only if the templates must change:   node scripts/prld-make-templates.js
//
// GIDC Options 5.0 library: project and single swing from KOPPENWALLER 1880 (the newer Proliner,
// serial 08-10543, software 4.1). Double swing from SANDERS 91 door 1 (an older Proliner, 8X-1455):
// it is given the two fields and two Reference layers the newer software adds to every opening,
// because no double from the newer Proliner was available on 18 Dec 2026.
// Stock library ("1.0"): project and single from WHItehouse 5531, the same double with the stock
// door attributes (Location, ProductionProfile, BlankDoor).
// Names, dates and attribute values are cleared; the shapes are replaced on every conversion.
const fs = require('fs'), path = require('path'), zlib = require('zlib');
const P = path.join(__dirname, '..', 'tools-site', 'prld');
const C = require(path.join(P, 'prld-codec.js'));
const V = require(path.join(P, 'prld-convert.js'));
const FIX = path.join(__dirname, '..', 'tests', 'fixtures', 'prld');
const load = f => C.splitFile(fs.readFileSync(path.join(FIX, f))).map(b => C.read(zlib.inflateSync(b)));
const S = x => (x instanceof C.Str ? x.t : null);
const short = c => c.split('.').pop();
const DBL = 'nl.prodim.prolinerSD.ProlinerDoor.OpeningInteriorDbl';

function build(projectFile, doubleFile) {
  const [sum, doc] = load(projectFile);
  const [, ddoc] = load(doubleFile);
  const single = doc.root.v.OpeningLst.items[0];
  // the double, cut loose from its own project, keeping its own model
  const memo = new Map();
  const dbl = V.clone(ddoc.root.v.OpeningLst.items.find(o => o.cls === DBL), memo);
  // newer software fields
  const sc = JSON.parse(JSON.stringify(ddoc.schemas[DBL]));
  for (const f of [['CustomReferenceHeight', 'B-8'], ['NReferencePointsToMeasure', 'B-5']]) {
    if (!sc.fields.some(x => x[0] === f[0])) { sc.fields.push(f); dbl.v[f[0]] = single.v[f[0]] || 0; }
  }
  sc.fields.sort((a, b) => (a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0));
  dbl.v.UserPosition = single.v.UserPosition; dbl.v.MsrFrameCheck = single.v.MsrFrameCheck;
  // Reference layers as the newer software writes them
  const dl = dbl.v.Model.v.Layer, sl = single.v.Model.v.Layer;
  const dPens = dbl.v.Model.v.Pens.v.List.items;
  for (const name of ['ActiveReference', 'PassiveReference']) {
    if (dl.v.List.items.some(l => S(l.v.ObjName) === name)) continue;
    const src = sl.v.List.items.find(l => S(l.v.ObjName) === name);
    const m = new Map([[sl, dl], [single.v.Model, dbl.v.Model]]);
    single.v.Model.v.Pens.v.List.items.forEach((p, i) => m.set(p, dPens.find(q => S(q.v.ObjName) === S(p.v.ObjName)) || dPens[i]));
    dl.v.List.items.push(V.clone(src, m));
  }
  // the double carries this library's door attributes
  dbl.v.Model.v.AttrLst = V.clone(single.v.Model.v.AttrLst);
  const schemas = Object.assign({}, ddoc.schemas, doc.schemas, { [DBL]: sc });
  const regs = Object.assign({}, ddoc.regs, doc.regs);
  const fieldOrder = Object.assign({}, V.classOrder(ddoc.root), V.classOrder(doc.root));
  // clear names and values
  const r = doc.root;
  r.v.Name = new C.Str('Template'); r.v.DateTime = new C.Str('01/01/2027 00:00:00');
  r.v.AttrLst.v.StrLst.items = r.v.AttrLst.v.StrLst.items.map(() => null);
  r.v.AttrLst.v.IsSetLst.items = r.v.AttrLst.v.IsSetLst.items.map(() => 0);
  single.v.Name = new C.Str('1'); dbl.v.Name = new C.Str('2');
  for (const o of [single, dbl]) {
    const al = o.v.Model.v.AttrLst;
    al.v.StrLst.items = al.v.StrLst.items.map(() => null); al.v.IsSetLst.items = al.v.IsSetLst.items.map(() => 0);
    o.v.Style = new C.Str('Style'); o.v.Remark = null;
  }
  r.v.OpeningLst.items = [single, dbl];
  sum.root.v.Name = new C.Str('Template');
  const se = sum.root.v.OpeningLst.items[0];
  const se2 = V.clone(se); se2.v.Name = new C.Str('2'); se.v.Name = new C.Str('1');
  sum.root.v.OpeningLst.items = [se, se2];
  const out = [C.write(sum), C.write({ root: r, schemas, regs, fieldOrder })];
  return C.joinFile(out.map(b => zlib.deflateSync(Buffer.from(b), { level: 6 })));
}
const gidc = build('KOPPENWALLER_1880.prld', 'SANDERS_91.prld');
const stock = build('WHItehouse_5531.prld', 'SANDERS_91.prld');
const js = `// Made by scripts/prld-make-templates.js from tests/fixtures/prld. Do not edit by hand.
// Real Proliner files (base64), one single and one double swing each, used by prld-convert.js.
(function (root) {
  var T = {
    gidc: '${Buffer.from(gidc).toString('base64')}',
    stock: '${Buffer.from(stock).toString('base64')}'
  };
  if (typeof module !== 'undefined' && module.exports) module.exports = T; else root.PRLD_TEMPLATES = T;
})(typeof self !== 'undefined' ? self : this);
`;
fs.writeFileSync(path.join(P, 'prld-templates.js'), js);
console.log('prld-templates.js written:', gidc.length, 'and', stock.length, 'bytes of PRLD');
