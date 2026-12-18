// Proliner PRLD archive codec (Prodim "proliner8" object stream). Worked out 18 Dec 2026 from six
// real Proliner files (tests/fixtures/prld); every byte of all six is read, and writing what was read
// gives back the same bytes. Works on ONE decompressed block; splitFile / joinFile handle the file.
// Stream tokens (big endian):
//   02 i16 len name        declare class (len >= 0), 02 ff80 u16 = array of class, 02 <neg> = builtin type
//   03 u16 len schema      schema of a class: u16 class, 01 00, u16 nFields [u16 type, u8 len, name]..., u16 nRefs [...]
//   04 u16 class           new object (gets next object id, content written later)
//   05 u16 class u32 n     new array of n items (gets next array id)
//   06 u16 len text        new string (gets next string id)
//   07 u16 len bytes       an object's field values, schema order (strings, objects, arrays as u32 ids)
//   08 u16 len bytes       an array's items
//   01                     end
// Objects are written breadth first; arrays wait until no object is pending.
(function (root) {
  'use strict';
  const BSIZE = { '-1': 1, '-3': 1, '-4': 2, '-5': 4, '-6': 8, '-8': 8, '-10': 4 };
  const isB = c => /^B-\d+$/.test(c);
  const isArr = c => c.startsWith('ARR<');
  const elemOf = c => c.slice(4, -1);

  class Str { constructor(t) { this.t = t; } }
  class Obj { constructor(cls, v, order) { this.cls = cls; this.v = v || {}; this.order = order || null; } }
  class Arr { constructor(cls, items) { this.cls = cls; this.items = items || []; } }

  // ---------- reading ----------
  function read(bytes) {
    const d = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
    const dv = new DataView(d.buffer, d.byteOffset, d.byteLength);
    const dec = new TextDecoder('latin1');
    let i = 0;
    const classes = [], schemas = {}, regs = {}, strings = [null], objs = [null], arrs = [null];
    let pendingDecl = [];
    const cname = k => classes[k];
    function tok() {
      const t = d[i];
      if (t === 2) {
        const v = dv.getInt16(i + 1);
        let n;
        if (v >= 0) { n = dec.decode(d.subarray(i + 3, i + 3 + v)); i += 3 + v; }
        else if (v === -128) { n = 'ARR<' + classes[dv.getUint16(i + 3)] + '>'; i += 5; }
        else { n = 'B' + v; i += 3; }
        classes.push(n); pendingDecl.push(n); return ['CLS', n];
      }
      if (t === 3) {
        const len = dv.getUint16(i + 1); let j = i + 3; const end = j + len;
        const cid = dv.getUint16(j); j += 4;
        const F = [], Rf = [];
        let nf = dv.getUint16(j); j += 2;
        for (let k = 0; k < nf; k++) { const ty = dv.getUint16(j); const ln = d[j + 2]; F.push([dec.decode(d.subarray(j + 3, j + 3 + ln)), classes[ty]]); j += 3 + ln; }
        let nr = dv.getUint16(j); j += 2;
        for (let k = 0; k < nr; k++) { const ty = dv.getUint16(j); const ln = d[j + 2]; Rf.push([dec.decode(d.subarray(j + 3, j + 3 + ln)), classes[ty]]); j += 3 + ln; }
        if (j !== end) throw new Error('schema length');
        schemas[classes[cid]] = { fields: F, refs: Rf };
        regs[classes[cid]] = pendingDecl.slice();
        i = end; pendingDecl = []; return ['SCHEMA', classes[cid]];
      }
      pendingDecl = [];
      if (t === 4) { const c = dv.getUint16(i + 1); i += 3; return ['NEW', classes[c]]; }
      if (t === 5) { const c = dv.getUint16(i + 1), n = dv.getUint32(i + 3); i += 7; return ['NEWARR', classes[c], n]; }
      if (t === 6 || t === 7 || t === 8) {
        const len = dv.getUint16(i + 1); const p = d.subarray(i + 3, i + 3 + len); i += 3 + len;
        return [t === 6 ? 'STR' : t === 7 ? 'RAW' : 'ARRDATA', p];
      }
      if (t === 1) { i += 1; return ['END']; }
      throw new Error('PRLD: unknown tag ' + t + ' at ' + i);
    }
    let t;
    do { t = tok(); } while (t[0] !== 'NEW');
    const rootO = { cls: t[1], kids: [] }; objs.push(rootO);
    const oq = [1], aq = [];
    function placeholders(rec, endTag) {
      for (;;) {
        const t = tok();
        if (t[0] === 'CLS' || t[0] === 'SCHEMA') continue;
        if (t[0] === 'NEW') { objs.push({ cls: t[1] }); oq.push(objs.length - 1); rec.kids.push(['o', objs.length - 1]); }
        else if (t[0] === 'NEWARR') { arrs.push({ cls: t[1], n: t[2] }); aq.push(arrs.length - 1); rec.kids.push(['a', arrs.length - 1]); }
        else if (t[0] === 'STR') { strings.push(new Str(dec.decode(t[1]))); rec.kids.push(['s', strings.length - 1]); }
        else if (t[0] === endTag) { rec.data = t[1]; return; }
        else throw new Error('PRLD: unexpected ' + t[0]);
      }
    }
    while (oq.length || aq.length) {
      if (oq.length) { const o = objs[oq.shift()]; o.kids = o.kids || []; placeholders(o, 'RAW'); }
      else { const a = arrs[aq.shift()]; a.kids = []; placeholders(a, 'ARRDATA'); }
    }
    if (tok()[0] !== 'END' || i !== d.length) throw new Error('PRLD: trailing data');
    // build graph
    const O = objs.map(o => o && new Obj(o.cls));
    const A = arrs.map(a => a && new Arr(a.cls));
    function val(dv2, j, ty) {
      if (isB(ty)) {
        const b = ty.slice(1);
        switch (b) {
          case '-1': case '-3': return [dv2.getUint8(j), 1];
          case '-4': return [dv2.getInt16(j), 2];
          case '-5': return [dv2.getInt32(j), 4];
          case '-6': return [Number(dv2.getBigInt64(j)), 8];
          case '-8': return [dv2.getFloat64(j), 8];
          case '-10': { const id = dv2.getUint32(j); return [id ? strings[id] : null, 4]; }
        }
        throw new Error('type ' + ty);
      }
      const id = dv2.getUint32(j);
      return [id ? (isArr(ty) ? A[id] : O[id]) : null, 4];
    }
    const kidName = (rec, list) => rec.kids.map(([k, id]) => {
      const target = k === 'o' ? O[id] : k === 'a' ? A[id] : strings[id];
      for (const [n, v] of list) if (v === target) return n;
      return null;
    });
    objs.forEach((o, n) => {
      if (!o) return;
      const sc = schemas[o.cls]; if (!sc) throw new Error('no schema for ' + o.cls);
      const dv2 = new DataView(o.data.buffer, o.data.byteOffset, o.data.byteLength); let j = 0;
      const list = [];
      for (const [name, ty] of sc.fields) { const [x, s] = val(dv2, j, ty); j += s; O[n].v[name] = x; list.push([name, x]); }
      for (const [name, ty] of sc.refs) { const [x, s] = val(dv2, j, ty); j += s; O[n].v[name] = x; list.push([name, x]); }
      if (j !== o.data.length) throw new Error('raw length ' + o.cls);
      O[n].order = kidName(o, list);
    });
    arrs.forEach((a, n) => {
      if (!a) return;
      const et = elemOf(a.cls);
      const dv2 = new DataView(a.data.buffer, a.data.byteOffset, a.data.byteLength); let j = 0;
      for (let k = 0; k < a.n; k++) { const [x, s] = val(dv2, j, et); j += s; A[n].items.push(x); }
      if (j !== a.data.length) throw new Error('array length ' + a.cls);
    });
    return { root: O[1], schemas, regs, classOrder: classes };
  }

  // ---------- writing ----------
  function write(doc) {
    const out = []; const enc = s => Array.from(s, c => c.charCodeAt(0) & 255);
    const u16 = n => [(n >> 8) & 255, n & 255];
    const u32 = n => [(n >>> 24) & 255, (n >>> 16) & 255, (n >>> 8) & 255, n & 255];
    const push = a => { for (const x of a) out.push(x); };
    const cidx = new Map(); const schemaDone = new Set();
    function decl(c) {
      if (cidx.has(c)) return cidx.get(c);
      if (isArr(c)) { const e = decl(elemOf(c)); push([2, 0xff, 0x80, ...u16(e)]); }
      else if (isB(c)) { push([2, ...u16((Number(c.slice(1)) + 65536) & 0xffff)]); }
      else { const b = enc(c); push([2, ...u16(b.length), ...b]); }
      cidx.set(c, cidx.size); return cidx.size - 1;
    }
    function schema(c) {
      if (schemaDone.has(c)) return; schemaDone.add(c);
      const sc = doc.schemas[c];
      for (const r of (doc.regs[c] || [])) decl(r);
      for (const [, t] of sc.fields.concat(sc.refs)) decl(t);
      const body = [...u16(cidx.get(c)), 1, 0, ...u16(sc.fields.length)];
      for (const [n, t] of sc.fields) { const b = enc(n); body.push(...u16(cidx.get(t)), b.length, ...b); }
      body.push(...u16(sc.refs.length));
      for (const [n, t] of sc.refs) { const b = enc(n); body.push(...u16(cidx.get(t)), b.length, ...b); }
      push([3, ...u16(body.length), ...body]);
    }
    const oid = new Map(), aid = new Map(), sid = new Map(); const oq = [], aq = [];
    function place(x) {
      if (x == null) return;
      if (x instanceof Str) { if (sid.has(x)) return; const b = enc(x.t); push([6, ...u16(b.length), ...b]); sid.set(x, sid.size + 1); }
      else if (x instanceof Obj) { if (oid.has(x)) return; const k = decl(x.cls); push([4, ...u16(k)]); oid.set(x, oid.size + 1); oq.push(x); }
      else if (x instanceof Arr) { if (aid.has(x)) return; const k = decl(x.cls); push([5, ...u16(k), ...u32(x.items.length)]); aid.set(x, aid.size + 1); aq.push(x); }
    }
    function enc1(x, ty) {
      if (isB(ty)) {
        const b = ty.slice(1); const buf = new DataView(new ArrayBuffer(8));
        switch (b) {
          case '-1': case '-3': return [x & 255];
          case '-4': buf.setInt16(0, x); return [...new Uint8Array(buf.buffer, 0, 2)];
          case '-5': buf.setInt32(0, x); return [...new Uint8Array(buf.buffer, 0, 4)];
          case '-6': buf.setBigInt64(0, BigInt(x)); return [...new Uint8Array(buf.buffer, 0, 8)];
          case '-8': buf.setFloat64(0, x); return [...new Uint8Array(buf.buffer, 0, 8)];
          case '-10': return u32(x ? sid.get(x) : 0);
        }
      }
      if (x == null) return u32(0);
      return u32(isArr(ty) ? aid.get(x) : oid.get(x));
    }
    decl(doc.root.cls); place(doc.root);
    while (oq.length || aq.length) {
      if (oq.length) {
        const o = oq.shift(); schema(o.cls); const sc = doc.schemas[o.cls];
        const all = sc.fields.concat(sc.refs);
        const order = ((doc.fieldOrder && doc.fieldOrder[o.cls]) || o.order || []).filter(Boolean);
        for (const n of order) place(o.v[n]);
        for (const [n] of all) place(o.v[n]);           // anything not in the recorded order
        const raw = []; for (const [n, t] of all) raw.push(...enc1(o.v[n], t));
        push([7, ...u16(raw.length), ...raw]);
      } else {
        const a = aq.shift(); const et = elemOf(a.cls);
        for (const x of a.items) place(x);
        const raw = []; for (const x of a.items) raw.push(...enc1(x, et));
        push([8, ...u16(raw.length), ...raw]);
      }
    }
    out.push(1);
    return Uint8Array.from(out);
  }

  // ---------- file container ----------
  const MARK = [0x5f, 0x3b, 0xa6, 0xd2, 0xbc, 0xa6, 0x7f, 0x33, 1, 0, 1, 0, 1];
  function splitFile(bytes) {
    const d = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
    const starts = [];
    for (let i = 0; i + 8 <= d.length; i++) {
      let hit = true; for (let k = 0; k < 8; k++) if (d[i + k] !== MARK[k]) { hit = false; break; }
      if (hit) { starts.push(i); i += 7; }
    }
    if (!starts.length || starts[0] !== 0) throw new Error('Not a Proliner PRLD file');
    return starts.map((s, n) => d.subarray(s + 13, n + 1 < starts.length ? starts[n + 1] : d.length));
  }
  function joinFile(compressedBlocks) {
    let len = 0; for (const b of compressedBlocks) len += MARK.length + b.length;
    const out = new Uint8Array(len); let p = 0;
    for (const b of compressedBlocks) { out.set(MARK, p); p += MARK.length; out.set(b, p); p += b.length; }
    return out;
  }
  const api = { read, write, splitFile, joinFile, Str, Obj, Arr };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.PrldCodec = api;
})(typeof self !== 'undefined' ? self : this);
