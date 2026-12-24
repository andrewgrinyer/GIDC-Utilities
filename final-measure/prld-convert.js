// Proliner PRLD <-> Proliner XML, swing doors (single and double). GIDC, 18 Dec 2026.
//
// prldToXml: gives the same XML, byte for byte, that Factory Door Pro exports (checked on all six
// fixture pairs, 30 doors). xmlToPrld: builds a PRLD from that XML, or from a preset XML with no
// measurements, starting from a real Proliner file kept in prld-templates.js. What the XML does not
// hold (the Proliner's raw 3D points, where it stood, seconds) cannot come back; the door outline,
// hinges, lock, sizes and every setting do. Only swing doors are measured (Andrew 18 Dec 2026).
//
// Browser: load prld-codec.js, prld-templates.js, prld-convert.js; then PrldConvert.prldToXml(bytes)
// and PrldConvert.xmlToPrld(text), both async. Node: require('./prld-convert.js').
(function (root) {
  'use strict';
  const isNode = typeof module !== 'undefined' && module.exports && typeof window === 'undefined';
  const C = isNode ? require('./prld-codec.js') : root.PrldCodec;
  const { Obj, Arr, Str } = C;
  const MM = 25.4;
  const TZ = 'America/Toronto';
  function parseXml(s) {
    s = s.replace(/^\uFEFF/, '');
    let i = 0; const rootN = { name: '#root', attrs: {}, kids: [], text: '' }; const stack = [rootN];
    const ent = t => t.replace(/&(lt|gt|amp|quot|apos|#\d+|#x[0-9a-f]+);/gi, (m, e) => ({ lt: '<', gt: '>', amp: '&', quot: '"', apos: "'" }[e.toLowerCase()] ||
      String.fromCharCode(e[1].toLowerCase() === 'x' ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10))));
    while (i < s.length) {
      const lt = s.indexOf('<', i);
      if (lt < 0) break;
      if (lt > i) stack[stack.length - 1].text += ent(s.slice(i, lt));
      if (s.startsWith('<?', lt)) { i = s.indexOf('?>', lt) + 2; continue; }
      if (s.startsWith('<!--', lt)) { i = s.indexOf('-->', lt) + 3; continue; }
      const gt = s.indexOf('>', lt); const body = s.slice(lt + 1, gt); i = gt + 1;
      if (body[0] === '/') { stack.pop(); continue; }
      const self = body.endsWith('/'); const b = self ? body.slice(0, -1) : body;
      const m = /^([^\s]+)/.exec(b); const node = { name: m[1], attrs: {}, kids: [], text: '' };
      for (const a of b.slice(m[1].length).matchAll(/([^\s=]+)\s*=\s*"([^"]*)"/g)) node.attrs[a[1]] = ent(a[2]);
      stack[stack.length - 1].kids.push(node);
      if (!self) stack.push(node);
    }
    return rootN.kids[0];
  }
  const kid = (n, name) => n && n.kids.find(k => k.name === name);
  const kids = (n, name) => n ? n.kids.filter(k => k.name === name) : [];
  const txt = (n, name) => { const k = kid(n, name); return k ? k.text.trim() : null; };
  const X = { parseXml, kid, kids, txt };

  // ---------- PRLD -> XML ----------
  const S = x => (x instanceof Str ? x.t : (x == null ? '' : String(x)));
  const f4 = mm => { let s = (mm / MM).toFixed(4); if (s === '-0.0000') s = '0.0000'; return s; };
  const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
  const yn = b => (b ? 'Yes' : 'No');
  const LR = n => (n ? 'Right' : 'Left');
  const short = c => c.split('.').pop();
  function localStamp(unix, tz) {
    const p = new Intl.DateTimeFormat('en-CA', { timeZone: tz || TZ, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })
      .formatToParts(new Date(unix * 1000)).reduce((a, x) => (a[x.type] = x.value, a), {});
    return `${p.year}-${p.month}-${p.day} ${p.hour}:${p.minute}`;
  }
  function attrPairs(al) {
    if (!al) return [];
    const defs = al.v.AttrDefLst ? al.v.AttrDefLst.v.AttrLst.items : [];
    const vals = al.v.StrLst ? al.v.StrLst.items : [];
    return defs.map((d, k) => [S(d.v.Name), vals[k] instanceof C.Str ? vals[k].t : '']);
  }
  function tag(t, v, ind) { return v === '' || v == null ? `${ind}<${t}/>` : `${ind}<${t}>${esc(v)}</${t}>`; }
  function blank(b, type, ind) {
    return `${ind}<BlankDoor Name="${esc(S(b.v.Name))}" Type="${type}" Width="${f4(b.v.Width)}" Height="${f4(b.v.Height)}"/>`;
  }
  function layers(model) {
    const out = {};
    const L = model && model.v.Layer && model.v.Layer.v.List ? model.v.Layer.v.List.items : [];
    for (const l of L) out[S(l.v.ObjName)] = (l.v.CntList ? l.v.CntList.items : []).filter(p => p.v.Contour && p.v.Contour.v.elemLst && p.v.Contour.v.elemLst.items.length);
    return out;
  }

  function toXml(projectDoc, opts) {
    opts = opts || {};
    const P = projectDoc.root, T = '\t';
    const lines = ['<?xml version="1.0" encoding="UTF-8"?>',
      `<ProlinerDoor Version="${esc(S(P.v.LibVersion))}" Unit="inch">`,
      `${T}<Project Name="${esc(S(P.v.Name))}" DateTime="${esc(S(P.v.DateTime))}">`,
      `${T}${T}<Measurements>`];
    for (const o of P.v.OpeningLst.items) {
      const v = o.v, dbl = short(o.cls) === 'OpeningInteriorDbl';
      const I = T.repeat(4), J = T.repeat(5), K = T.repeat(6);
      lines.push(`${T}${T}${T}<Measurement Name="${esc(S(v.Name))}">`);
      lines.push(tag('CornerPoints', yn(v.MsrCorner), I));
      lines.push(`${I}<${dbl ? 'InteriorDouble' : 'Interior'}>`);
      lines.push(tag('TemplateName', S(v.TemplateName), J));
      lines.push(`${J}<OpeningTolerance Approved="${yn(v.OpeningApproved)}">${f4(v.OpeningTol)}</OpeningTolerance>`);
      lines.push(tag('OpeningBottomTolerance', f4(v.OpeningBottomTol), J));
      lines.push(tag('OpeningTopTolerance', f4(v.OpeningTopTol), J));
      if (dbl) lines.push(`${J}<DoorTolerance ActiveApproved="${yn(v.ActiveDoorApproved)}" PassiveApproved="${yn(v.PassiveDoorApproved)}">${f4(v.DoorTol)}</DoorTolerance>`);
      else lines.push(`${J}<DoorTolerance Approved="${yn(v.DoorApproved)}">${f4(v.DoorTol)}</DoorTolerance>`);
      lines.push(tag('DoorBottomTolerance', f4(v.DoorBottomTol), J));
      lines.push(tag('DoorTopTolerance', f4(v.DoorTopTol), J));
      lines.push(tag('ProlinerPosition', v.Position ? 'Inside' : 'Outside', J));
      lines.push(tag('SwingDirection', v.Swing ? 'Outside' : 'Inside', J));
      lines.push(tag('Handing', LR(v.Handing), J));
      lines.push(tag('Style', S(v.Style), J));
      lines.push(tag('Thickness', S(v.Thickness), J));
      lines.push(tag('Reveal', f4(v.Reveal), J));
      lines.push(tag('TopReveal', f4(v.TopReveal), J));
      lines.push(tag('FloorReveal', f4(v.FloorReveal), J));
      lines.push(tag('FloorOffset', f4(v.FloorOffset), J));
      lines.push(tag('FloorReference', S(v.FloorRef), J));
      const h = v.Hinges.v, k = v.Locks.v;
      lines.push(`${J}<Hinges>`);
      lines.push(tag('Quantity', String(h.Qty), K));
      lines.push(tag('Backset', S(h.Backset), K));
      lines.push(tag('Type', S(h.Type), K));
      if (h.Msr === 1) lines.push(tag('Measure', 'Yes', K));
      if (!dbl) lines.push(tag('Side', LR(v.HingeSide), K));
      lines.push(`${J}</Hinges>`);
      lines.push(`${J}<Locks>`);
      lines.push(tag('Quantity', String(k.Qty), K));
      lines.push(tag('Backset', S(k.Backset), K));
      lines.push(tag('Type', S(k.Type), K));
      if (dbl) lines.push(tag('PassiveType', S(k.Type3), K));
      if (k.Msr === 1) lines.push(tag('Measure', 'Yes', K));
      else if (!dbl) lines.push(tag('Measure', 'No', K)); // FDP: a single's lock not measured says No, a double's says nothing (Wendland 7757, 19 Dec)
      lines.push(`${J}</Locks>`);
      if (dbl) {
        lines.push(tag('ActiveSide', LR(v.ActiveSide), J));
        lines.push(tag('SwingType', v.DoubleSwing === 2 ? '' : String(v.DoubleSwing), J));
        lines.push(tag('Type', v.DoubleType === 2 ? 'Symmetrical' : 'Asymmetrical', J));
        lines.push(tag('Split', v.DoubleType === 2 ? '0.0000' : f4(v.Split), J));
        lines.push(tag('Astragal', f4(v.Astragal), J));
        if (v.ActiveBlankSuggestion) lines.push(blank(v.ActiveBlankSuggestion, 'Active', J));
        if (v.PassiveBlankSuggestion) lines.push(blank(v.PassiveBlankSuggestion, 'Passive', J));
      } else if (v.BlankSuggestion) lines.push(blank(v.BlankSuggestion, 'Active', J));
      lines.push(`${I}</${dbl ? 'InteriorDouble' : 'Interior'}>`);
      const Ls = layers(v.Model);
      const mir = v.Position !== v.Swing;   // Proliner keeps the door seen from the swing side; the XML is seen from where the Proliner stood
      const wOf = side => { const b = dbl ? (side === 'Passive' ? v.PassiveBlank : v.ActiveBlank) : v.Blank; return b ? b.v.Width : 0; };
      const measured = Object.values(Ls).some(a => a.length);
      if (measured) {
        lines.push(`${I}<MeasurementData DateTime="${localStamp(v.MsrDateTime, opts.timeZone)}">`);
        const groups = [['Opening', [['ActiveOpening', 'Active'], ['PassiveOpening', 'Passive']], 'poly'],
          ['Hinges', [['ActiveHinges', 'Active'], ['PassiveHinges', 'Passive']], 'points'],
          ['Locks', [['Locks', null]], 'points']];
        for (const [gname, parts, kind] of groups) {
          const present = parts.filter(([ln]) => (Ls[ln] || []).length);
          if (!present.length) continue;
          lines.push(`${J}<Layer Name="${gname}">`);
          for (const [ln, cn] of present) {
            lines.push(cn ? `${K}<Contour Name="${cn}">` : `${K}<Contour>`);
            const L7 = T.repeat(7);
            if (kind === 'poly') {
              for (const poly of Ls[ln]) {
                const el = poly.v.Contour.v.elemLst.items;
                let pts = [[el[0].v.P1x, el[0].v.P1y]].concat(el.map(e => [e.v.P2x, e.v.P2y]));
                if (mir) { const W = wOf(cn); const q = el.map(e => [W - e.v.P1x, e.v.P1y]); pts = q.slice().reverse(); pts.push(pts[0]); }
                lines.push(`${L7}<Move>${f4(pts[0][0])},${f4(pts[0][1])}</Move>`);
                for (const p of pts.slice(1)) lines.push(`${L7}<Line>${f4(p[0])},${f4(p[1])}</Line>`);
              }
            } else for (const poly of Ls[ln]) {
              const e = poly.v.Contour.v.elemLst.items[0];
              const x = mir ? wOf(cn || 'Active') - e.v.P1x : e.v.P1x;
              lines.push(`${L7}<Point>${f4(x)},${f4(e.v.P1y)}</Point>`);
            }
            lines.push(`${K}</Contour>`);
          }
          lines.push(`${J}</Layer>`);
        }
        if (dbl) {
          if (v.ActiveBlank) lines.push(blank(v.ActiveBlank, 'Active', J));
          if (v.PassiveBlank) lines.push(blank(v.PassiveBlank, 'Passive', J));
          if (v.ActiveBlankMin) lines.push(blank(v.ActiveBlankMin, 'Active', J));
          if (v.PassiveBlankMin) lines.push(blank(v.PassiveBlankMin, 'Passive', J));
        } else {
          if (v.Blank) lines.push(blank(v.Blank, 'Active', J));
          if (v.BlankMin) lines.push(blank(v.BlankMin, 'Active', J));
        }
        lines.push(`${I}</MeasurementData>`);
      }
      for (const [n, val] of attrPairs(v.Model && v.Model.v.AttrLst)) lines.push(tag(n, val, I));
      lines.push(`${T}${T}${T}</Measurement>`);
    }
    lines.push(`${T}${T}</Measurements>`);
    for (const [n, val] of attrPairs(P.v.AttrLst)) lines.push(tag(n, val, T + T));
    lines.push(`${T}</Project>`, '</ProlinerDoor>');
    return lines.join('\r\n') + '\r\n\r\n';
  }

  // ---------- XML -> PRLD ----------
  const sx = x => (x instanceof Str ? x.t : null);
  const str = t => (t == null || t === '' ? null : new Str(String(t)));
  const mm = t => (t == null || t === '' ? 0 : parseFloat(t) * MM);
  function clone(x, memo) {
    memo = memo || new Map();
    if (x == null || typeof x !== 'object') return x;
    if (memo.has(x)) return memo.get(x);
    let y;
    if (x instanceof Str) { y = new Str(x.t); memo.set(x, y); return y; }
    if (x instanceof Arr) { y = new Arr(x.cls, []); memo.set(x, y); y.items = x.items.map(i => clone(i, memo)); return y; }
    y = new Obj(x.cls, {}, x.order ? x.order.slice() : null); memo.set(x, y);
    for (const k of Object.keys(x.v)) y.v[k] = clone(x.v[k], memo);
    return y;
  }
  function layerMap(op) { const m = {}; for (const l of op.v.Model.v.Layer.v.List.items) m[sx(l.v.ObjName)] = l; return m; }

  // local wall time in tz -> unix seconds
  function unixFromLocal(stamp, tz) {
    const m = /(\d{4})-(\d\d)-(\d\d)[ T](\d\d):(\d\d)(?::(\d\d))?/.exec(stamp || ''); if (!m) return Math.floor(Date.now() / 1000);
    const guess = Date.UTC(+m[1], m[2] - 1, +m[3], +m[4], +m[5], +(m[6] || 0)) / 1000;
    const f = new Intl.DateTimeFormat('en-CA', { timeZone: tz || TZ, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23' });
    const at = t => { const p = f.formatToParts(new Date(t * 1000)).reduce((a, x) => (a[x.type] = x.value, a), {}); return Date.UTC(+p.year, p.month - 1, +p.day, +p.hour, +p.minute, +p.second) / 1000; };
    let t = guess - (at(guess) - guess); t = guess - (at(t) - t); return t;
  }
  function setAttrs(al, values) { // values: name -> text or null
    if (!al) return;
    const defs = al.v.AttrDefLst.v.AttrLst.items;
    al.v.StrLst.items = defs.map(d => { const v = values[sx(d.v.Name)]; return v ? new Str(v) : null; });
    al.v.IsSetLst.items = defs.map(d => (values[sx(d.v.Name)] ? 1 : 0));
  }
  // a new outline object like proto, without proto's links (Parent, Pen are set by the caller)
  function polyBase(proto) {
    const p = new Obj(proto.cls, {}, null);
    for (const [k, v] of Object.entries(proto.v)) p.v[k] = (v instanceof Obj || v instanceof Arr) ? null : v;
    if (proto.v.Contour) p.v.Contour = clone(proto.v.Contour);
    return p;
  }
  function polyEmpty(proto) { const p = polyBase(proto); p.v.Contour = null; p.v.PtList = null; p.v.ContModified = 0; p.order = ['Pen']; return p; }
  function line(proto, a, b, bpar) { const e = clone(proto); Object.assign(e.v, { P1x: a[0], P1y: a[1], P1z: 0, P2x: b[0], P2y: b[1], P2z: 0, bPar: bpar }); return e; }
  // closed outline from points (first point not repeated)
  function polyOutline(proto, elemProto, pts) {
    const p = polyBase(proto); p.v.PtList = null; p.v.ContModified = 1; p.v.Closed = 1; p.order = ['Pen', 'Contour'];
    let bp = 0; const els = [];
    for (let i = 0; i < pts.length; i++) {
      const a = pts[i], b = pts[(i + 1) % pts.length];
      els.push(line(elemProto, a, b, bp)); bp += Math.hypot(b[0] - a[0], b[1] - a[1]);
    }
    p.v.Contour.v.elemLst.items = els; return p;
  }
  function polyPoint(proto, elemProto, pt, closed) {
    const p = polyBase(proto); p.v.PtList = null; p.v.ContModified = 1; p.v.Closed = closed; p.order = ['Pen', 'Contour'];
    p.v.Contour.v.elemLst.items = [line(elemProto, pt, pt, 0)]; return p;
  }
  function readPts(contour) {
    return contour.kids.filter(k => /^(Move|Line|Point)$/.test(k.name)).map(k => k.text.trim().split(',').map(v => parseFloat(v) * MM));
  }
  function deviation(proto, outline, W, H) {
    // Left/Right/Top/Bottom: how far the opening comes inside the blank at its tightest point, per side
    const d = clone(proto); if (!outline.length) return d;
    const E = 50; // a point within 50 mm of a blank edge belongs to that edge (corners count for both)
    const xsL = outline.filter(p => p[0] < E).map(p => p[0]), xsR = outline.filter(p => p[0] > W - E).map(p => W - p[0]);
    const ysT = outline.filter(p => p[1] > H - E).map(p => H - p[1]), ysB = outline.filter(p => p[1] < E).map(p => p[1]);
    const mx = a => a.length ? Math.max(...a) : 0, mn = a => a.length ? Math.min(...a) : 0;
    Object.assign(d.v, { Left: mx(xsL), Right: mx(xsR), Top: mx(ysT), Bottom: mx(ysB), MinLeft: mn(xsL), MinRight: mn(xsR), MinTop: mn(ysT), MinBottom: mn(ysB) });
    return d;
  }

  function nowStamp(tz) { // the newer Proliner writes MM/DD/YYYY HH:MM:SS
    const p = new Intl.DateTimeFormat('en-CA', { timeZone: tz || TZ, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23' })
      .formatToParts(new Date()).reduce((a, x) => (a[x.type] = x.value, a), {});
    return `${p.month}/${p.day}/${p.year} ${p.hour}:${p.minute}:${p.second}`;
  }
  // tpl: { doc: decoded template doc, single: OpeningInterior, double: OpeningInteriorDbl, summary: decoded block 0 doc }
  function fromXml(xmlText, tpl, opts) {
    opts = opts || {};
    const x = X.parseXml(xmlText);
    if (!x || x.name !== 'ProlinerDoor') throw new Error('Not a Proliner XML file');
    const xp = X.kid(x, 'Project');
    const proj = clone(tpl.doc.root); // project shell
    proj.v.Name = str(xp.attrs.Name || 'Project');
    proj.v.DateTime = str(xp.attrs.DateTime || nowStamp(opts.timeZone));
    proj.v.LibVersion = str(x.attrs.Version || sx(proj.v.LibVersion));
    const pAttrs = {}; for (const d of proj.v.AttrLst.v.AttrDefLst.v.AttrLst.items) pAttrs[sx(d.v.Name)] = X.txt(xp, sx(d.v.Name)) || null;
    setAttrs(proj.v.AttrLst, pAttrs);
    const ops = [];
    for (const m of X.kids(X.kid(xp, 'Measurements'), 'Measurement')) {
      const di = X.kid(m, 'InteriorDouble'), si = X.kid(m, 'Interior');
      if (!di && !si) throw new Error('Door ' + (m.attrs.Name || '?') + ' is not a swing door; only single and double swing doors are carried in a PRLD here');
      const dbl = !!di, I = di || si;
      const o = clone(dbl ? tpl.double : tpl.single); const v = o.v;
      const t = n => X.txt(I, n);
      v.Name = str(m.attrs.Name);
      v.MsrCorner = X.txt(m, 'CornerPoints') === 'Yes' ? 1 : 0;
      v.TemplateName = str(t('TemplateName'));
      const ot = X.kid(I, 'OpeningTolerance'), dt = X.kid(I, 'DoorTolerance');
      v.OpeningTol = mm(ot && ot.text); v.OpeningApproved = ot && ot.attrs.Approved === 'No' ? 0 : 1;
      v.OpeningBottomTol = mm(t('OpeningBottomTolerance')); v.OpeningTopTol = mm(t('OpeningTopTolerance'));
      v.DoorTol = mm(dt && dt.text);
      if (dbl) { v.ActiveDoorApproved = dt && dt.attrs.ActiveApproved === 'No' ? 0 : 1; v.PassiveDoorApproved = dt && dt.attrs.PassiveApproved === 'No' ? 0 : 1; }
      else v.DoorApproved = dt && dt.attrs.Approved === 'No' ? 0 : 1;
      v.DoorBottomTol = mm(t('DoorBottomTolerance')); v.DoorTopTol = mm(t('DoorTopTolerance'));
      v.Position = t('ProlinerPosition') === 'Inside' ? 1 : 0;
      v.Swing = t('SwingDirection') === 'Outside' ? 1 : 0;
      v.Handing = t('Handing') === 'Right' ? 1 : 0;
      v.Style = str(t('Style')); v.Thickness = str(t('Thickness'));
      v.Reveal = mm(t('Reveal')); v.TopReveal = mm(t('TopReveal')); v.FloorReveal = mm(t('FloorReveal')); v.FloorOffset = mm(t('FloorOffset'));
      v.FloorRef = str(t('FloorReference'));
      const H = X.kid(I, 'Hinges'), L = X.kid(I, 'Locks');
      const h = v.Hinges.v, k = v.Locks.v;
      h.Qty = parseInt(X.txt(H, 'Quantity') || '0', 10); h.Backset = str(X.txt(H, 'Backset')); h.Type = str(X.txt(H, 'Type'));
      h.Msr = X.txt(H, 'Measure') === 'Yes' ? 1 : (dbl ? 3 : 0);
      if (!dbl) v.HingeSide = X.txt(H, 'Side') === 'Right' ? 1 : 0;
      k.Qty = parseInt(X.txt(L, 'Quantity') || '0', 10); k.Backset = str(X.txt(L, 'Backset')); k.Type = str(X.txt(L, 'Type'));
      k.Msr = X.txt(L, 'Measure') === 'Yes' ? 1 : (dbl || X.txt(L, 'Measure') === 'No' ? 3 : 0); // a single's No is 3 in the real file (Wendland door 2)
      if (dbl) k.Type3 = str(X.txt(L, 'PassiveType'));
      const blankOf = (b, proto) => { const n = clone(proto); n.v.Name = str(b.attrs.Name); n.v.Width = mm(b.attrs.Width); n.v.Height = mm(b.attrs.Height); return n; };
      const bproto = tpl.blank;
      const sugg = X.kids(I, 'BlankDoor');
      if (dbl) {
        v.ActiveSide = t('ActiveSide') === 'Right' ? 1 : 0;
        v.DoubleSwing = t('SwingType') ? parseInt(t('SwingType'), 10) || 2 : 2;
        v.DoubleType = (t('Type') || 'Symmetrical') === 'Symmetrical' ? 2 : 1;
        if (v.DoubleType !== 2) v.Split = mm(t('Split'));
        v.Astragal = mm(t('Astragal'));
        const a = sugg.find(b => b.attrs.Type !== 'Passive'), p = sugg.find(b => b.attrs.Type === 'Passive');
        v.ActiveBlankSuggestion = a ? blankOf(a, bproto) : null; v.PassiveBlankSuggestion = p ? blankOf(p, bproto) : null;
      } else v.BlankSuggestion = sugg.length ? blankOf(sugg[0], bproto) : null;

      // measurement
      const md = X.kid(m, 'MeasurementData');
      const lay = layerMap(o);
      const pens = o.v.Model.v.Pens && o.v.Model.v.Pens.v.List ? o.v.Model.v.Pens.v.List.items : [];
      const penName = tpl.polyProto.v.Pen ? sx(tpl.polyProto.v.Pen.v.ObjName) : 'Pointer';
      const pen = pens.find(p => sx(p.v.ObjName) === penName) || pens[0] || null;
      const own = (l, p) => { p.v.Parent = l; p.v.Pen = pen; };
      const polyProto = tpl.polyProto, elemProto = tpl.elemProto;
      const sides = dbl ? ['Active', 'Passive'] : ['Active'];
      if (!md) {
        v.State = 0; v.MsrDateTime = 0;
        for (const n of ['Blank', 'BlankMin', 'DoorDeviation', 'ActiveBlank', 'ActiveBlankMin', 'ActiveDoorDeviation', 'PassiveBlank', 'PassiveBlankMin', 'PassiveDoorDeviation']) if (n in v) v[n] = null;
        for (const [n, l] of Object.entries(lay)) {
          if (/Opening$|Reference$|^Panel$/.test(n)) { l.v.CntList = new Arr(l.v.CntList ? l.v.CntList.cls : tpl.cntListCls, [polyEmpty(polyProto)]); l.order = ['ObjName', 'CntList', 'XmlArchive']; }
          else { l.v.CntList = null; l.order = ['ObjName', 'XmlArchive']; }
          for (const p of (l.v.CntList ? l.v.CntList.items : [])) own(l, p);
        }
      } else {
        v.State = 1; v.MsrDateTime = unixFromLocal(md.attrs.DateTime, opts.timeZone);
        o.v.Model.v.DateCreated = v.MsrDateTime; o.v.Model.v.DateModified = v.MsrDateTime;
        const bl = X.kids(md, 'BlankDoor');
        const pick = (side, min) => bl.find(b => (b.attrs.Type || 'Active') === side && ((b.attrs.Name === 'Minimum') === min));
        const W = {}, Hh = {};
        for (const sd of sides) {
          const b = pick(sd, false), bm = pick(sd, true);
          const key = dbl ? sd : '';
          v[key + 'Blank'] = b ? blankOf(b, bproto) : null;
          v[key + 'BlankMin'] = bm ? blankOf(bm, bproto) : null;
          W[sd] = b ? mm(b.attrs.Width) : 0; Hh[sd] = b ? mm(b.attrs.Height) : 0;
        }
        const mir = v.Position !== v.Swing;
        const unmirror = (sd, pts) => mir ? pts.map(p => [W[sd] - p[0], p[1]]) : pts;
        const layerX = n => X.kids(md, 'Layer').find(l => l.attrs.Name === n);
        const contourX = (l, sd) => l && l.kids.find(c => c.name === 'Contour' && (sd ? c.attrs.Name === sd : true));
        const setPolys = (ln, polys) => {
          const l = lay[ln]; if (!l) return;
          if (polys) { l.v.CntList = new Arr(tpl.cntListCls, polys); l.order = ['ObjName', 'CntList', 'XmlArchive']; for (const p of polys) own(l, p); }
          else { l.v.CntList = null; l.order = ['ObjName', 'XmlArchive']; }
        };
        for (const sd of ['Active', 'Passive']) {
          const c = sides.includes(sd) ? contourX(layerX('Opening'), sd) : null;
          let outline = [];
          if (c) {
            let pts = readPts(c); if (pts.length > 1) pts.pop(); // closing point repeats the first
            outline = mir ? unmirror(sd, pts).reverse() : pts;
            setPolys(sd + 'Opening', [polyOutline(polyProto, elemProto, outline)]);
          } else setPolys(sd + 'Opening', [polyEmpty(polyProto)]);
          const hc = sides.includes(sd) ? contourX(layerX('Hinges'), sd) : null;
          setPolys(sd + 'Hinges', hc ? unmirror(sd, readPts(hc)).map(p => polyPoint(polyProto, elemProto, p, dbl ? 1 : 0)) : null);
          if (sides.includes(sd) && W[sd]) setPolys(sd + 'Reference', [polyPoint(polyProto, elemProto, [W[sd] / 2, Hh[sd] / 2], 1)]);
          else setPolys(sd + 'Reference', [polyEmpty(polyProto)]);
          const devKey = dbl ? sd + 'DoorDeviation' : 'DoorDeviation';
          if (sides.includes(sd)) v[devKey] = outline.length ? deviation(tpl.deviation, outline, W[sd], Hh[sd]) : null;
        }
        const lc = contourX(layerX('Locks'));
        setPolys('Locks', lc ? unmirror('Active', readPts(lc)).map(p => polyPoint(polyProto, elemProto, p, 0)) : null);
        setPolys('Panel', [polyEmpty(polyProto)]);
      }
      // opening attributes (BlankDoorWxH_WxH, HingePos, LockPos or Location, ProductionProfile, BlankDoor)
      const al = o.v.Model.v.AttrLst; const vals = {};
      for (const d of al.v.AttrDefLst.v.AttrLst.items) { const n = sx(d.v.Name); const kk = m.kids.find(z => z.name === n && !z.attrs.Type); vals[n] = kk ? kk.text.trim() || null : null; }
      setAttrs(al, vals);
      ops.push(o);
    }
    proj.v.OpeningLst = new Arr(tpl.doc.root.v.OpeningLst.cls, ops);
    // block 0: project summary
    const sum = clone(tpl.summary.root);
    sum.v.Name = str(sx(proj.v.Name));
    const sp = tpl.summary.root.v.OpeningLst.items[0];
    sum.v.OpeningLst = new Arr(tpl.summary.root.v.OpeningLst.cls, ops.map(o => { const s = clone(sp); s.v.Name = str(sx(o.v.Name)); s.v.State = o.v.State; s.v.MsrDateTime = o.v.MsrDateTime; s.v.Failed = 0; return s; }));
    return [{ root: sum, schemas: tpl.summary.schemas, regs: tpl.summary.regs, fieldOrder: tpl.summary.fieldOrder }, { root: proj, schemas: tpl.doc.schemas, regs: tpl.doc.regs, fieldOrder: tpl.doc.fieldOrder }];
  }

  // ---------- templates ----------
  // prld-templates.js holds real Proliner files (made by scripts/prld-make-templates.js from
  // tests/fixtures/prld): GIDC Options 5.0 library, and the stock library ("1.0").
  // Each holds one single swing then one double swing; block 0 is the project summary.
  function templateFrom(bytesBlocks) {
    const [sum, doc] = bytesBlocks.map(b => C.read(b));
    const ops = doc.root.v.OpeningLst.items;
    const single = ops.find(o => short(o.cls) === 'OpeningInterior'), double = ops.find(o => short(o.cls) === 'OpeningInteriorDbl');
    const ao = single.v.Model.v.Layer.v.List.items.find(l => sx(l.v.ObjName) === 'ActiveOpening');
    const polyProto = ao.v.CntList.items[0];
    doc.fieldOrder = classOrder(doc.root); sum.fieldOrder = classOrder(sum.root);
    return { doc, summary: sum, single, double, blank: single.v.Blank, deviation: single.v.DoorDeviation,
      polyProto, elemProto: polyProto.v.Contour.v.elemLst.items[0], cntListCls: ao.v.CntList.cls };
  }
  // the order each class writes its new strings and objects, merged over every object in the file
  function classOrder(rootObj) {
    const out = {}, seen = new Set(), stack = [rootObj];
    while (stack.length) {
      const x = stack.pop(); if (!x || typeof x !== 'object' || seen.has(x)) continue; seen.add(x);
      if (x instanceof Arr) { for (const i of x.items) stack.push(i); continue; }
      if (!(x instanceof Obj)) continue;
      const list = out[x.cls] || (out[x.cls] = []);
      let at = -1;
      for (const n of (x.order || []).filter(Boolean)) {
        const k = list.indexOf(n);
        if (k < 0) { list.splice(at + 1, 0, n); at = at + 1; } else at = Math.max(at, k);
      }
      for (const v of Object.values(x.v)) stack.push(v);
    }
    return out;
  }

  // ---------- compression (zlib, as the Proliner writes it) ----------
  async function inflate(u8) {
    if (isNode) return new Uint8Array(require('zlib').inflateSync(u8));
    // Older Safari (iPad, Andrew 19 Dec) has no DecompressionStream: use fflate.js (MIT, loaded beside this file)
    if (typeof DecompressionStream === 'undefined') { if (!root.fflate) throw new Error('fflate.js did not load'); return root.fflate.unzlibSync(u8); }
    const ds = new DecompressionStream('deflate');
    return new Uint8Array(await new Response(new Blob([u8]).stream().pipeThrough(ds)).arrayBuffer());
  }
  async function deflate(u8) {
    if (isNode) return new Uint8Array(require('zlib').deflateSync(u8, { level: 6 }));
    if (typeof CompressionStream === 'undefined') { if (!root.fflate) throw new Error('fflate.js did not load'); return root.fflate.zlibSync(u8, { level: 6 }); }
    const cs = new CompressionStream('deflate');
    return new Uint8Array(await new Response(new Blob([u8]).stream().pipeThrough(cs)).arrayBuffer());
  }
  const b64 = s => isNode ? new Uint8Array(Buffer.from(s, 'base64')) : Uint8Array.from(atob(s), c => c.charCodeAt(0));
  const tplCache = {};
  async function template(lib) {
    const key = lib === 'stock' ? 'stock' : 'gidc';
    if (tplCache[key]) return tplCache[key];
    const T = isNode ? require('./prld-templates.js') : root.PRLD_TEMPLATES;
    const blocks = await Promise.all(C.splitFile(b64(T[key])).map(inflate));
    return (tplCache[key] = templateFrom(blocks));
  }
  async function readPrld(bytes) {
    const blocks = await Promise.all(C.splitFile(bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes)).map(inflate));
    if (blocks.length < 2) throw new Error('This PRLD file has no project in it');
    const docs = blocks.map(b => C.read(b));
    return { summary: docs[0], project: docs[1] };
  }

  // PRLD bytes -> { xml, name, doors }
  async function prldToXml(bytes, opts) {
    const { project } = await readPrld(bytes);
    const r = project.root;
    if (short(r.cls) !== 'Project') throw new Error('This PRLD file is not a door project');
    for (const o of r.v.OpeningLst.items) if (!/^OpeningInterior(Dbl)?$/.test(short(o.cls))) throw new Error('Door ' + S(o.v.Name) + ' is not a swing door (' + short(o.cls) + ')');
    return { xml: toXml(project, opts), name: S(r.v.Name), doors: r.v.OpeningLst.items.length };
  }
  // XML text -> PRLD bytes
  async function xmlToPrld(xmlText, opts) {
    opts = opts || {};
    const v = /<ProlinerDoor[^>]*Version="([^"]*)"/.exec(xmlText);
    const lib = opts.library || (v && v[1] === '1.0' ? 'stock' : 'gidc');
    const tpl = await template(lib);
    const docs = fromXml(xmlText, tpl, opts);
    const raw = docs.map(d => C.write(d));
    return C.joinFile(await Promise.all(raw.map(deflate)));
  }

  const api = { prldToXml, xmlToPrld, readPrld, toXml, fromXml, parseXml, clone, templateFrom, classOrder, unixFromLocal, localStamp, inflate, deflate };
  if (isNode) module.exports = api; else root.PrldConvert = api;
})(typeof self !== 'undefined' ? self : this);
