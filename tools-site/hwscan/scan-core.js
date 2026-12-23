/* Hardware Scan Test core (Tools 3.94, Andrew 22 Dec 2026). No page code here,
   so it can be tested on its own and reused by the handle tool later.

   readCode(raw) turns whatever a hand scanner or camera gave into:
     {raw, clean, digits, kind, valid, keys}
   keys are every form the code may be filed under: a GTIN padded to 14
   digits (so 12 digit UPC, 13 digit EAN and 14 digit case codes all meet),
   a UPC-E expanded to UPC-A, and the plain text for anything else
   (QR codes, Schlage item numbers).

   Never guesses: a code matches only when one of its keys is in a list. */
(function(root){
  'use strict';

  /* Scanners can put an AIM prefix (]E0, ]C1 ...) and control characters in
     front of the code, and some send a trailing Tab or Enter. */
  function clean(raw){
    var s = String(raw == null ? '' : raw).replace(/[\u0000-\u001f\u007f]/g, '').trim();
    s = s.replace(/^\][A-Za-z][0-9A-Za-z]/, '');
    return s.trim();
  }

  /* GS1 check digit of a string of digits whose last digit is the check. */
  function checkOk(d){
    if(!/^\d{8,14}$/.test(d)) return false;
    var sum = 0, n = d.length;
    for(var i = n - 2, w = 3; i >= 0; i--, w = (w === 3 ? 1 : 3)) sum += (+d[i]) * w;
    return (10 - (sum % 10)) % 10 === +d[n - 1];
  }

  /* UPC-E (8 digits, number system 0 or 1) to the full 12 digit UPC-A. */
  function upcEtoA(e){
    if(!/^[01]\d{7}$/.test(e)) return '';
    var ns = e[0], m = e.slice(1, 7), ck = e[7], last = m[5], a;
    if(last <= '2')      a = m.slice(0, 2) + last + '0000' + m.slice(2, 5);
    else if(last === '3') a = m.slice(0, 3) + '00000' + m.slice(3, 5);
    else if(last === '4') a = m.slice(0, 4) + '00000' + m[4];
    else                  a = m.slice(0, 5) + '0000' + last;
    return ns + a + ck;
  }

  function textKey(s){ return 'T:' + String(s).toUpperCase().replace(/[^0-9A-Z]/g, ''); }
  function gtinKey(d){ return 'G:' + ('00000000000000' + d).slice(-14); }

  function readCode(raw){
    var c = clean(raw), d = c.replace(/\s+/g, ''), out = {raw: String(raw == null ? '' : raw), clean: c,
      digits: '', kind: 'Text', valid: null, keys: []};
    if(/^\d+$/.test(d)){
      out.digits = d;
      var L = d.length;
      out.kind = L === 12 ? 'UPC-A (12 digits)' : L === 13 ? 'EAN-13 (13 digits)' : L === 14 ? 'GTIN-14 (14 digits)'
               : L === 8 ? 'UPC-E or EAN-8 (8 digits)' : L === 11 ? '11 digits (UPC with check digit missing?)'
               : L + ' digits';
      if(L === 8 || L === 12 || L === 13 || L === 14){
        out.valid = checkOk(d);
        out.keys.push(gtinKey(d));
        if(L === 8){
          var a = upcEtoA(d);
          if(a && checkOk(a)){ out.keys.push(gtinKey(a)); out.upca = a; if(!out.valid) out.valid = true; }
        }
      }
      out.keys.push(textKey(d));
    } else if(c){
      out.keys.push(textKey(c));
    }
    return out;
  }

  /* The key an official row or a taught code is filed under. */
  function keyOf(code){
    var r = readCode(code);
    return r.keys[0] || '';
  }

  /* index(list) -> {key: row}. Each row may give upc and/or item; both are
     filed, so a QR code holding the item number finds it too. */
  function index(list){
    var m = {};
    (list || []).forEach(function(row){
      [row.upc, row.ean, row.gtin].forEach(function(u){ if(u){ readCode(u).keys.forEach(function(k){ if(k[0] === 'G' || !m[k]) m[k] = row; }); } });
      if(row.item) m[textKey(row.item)] = m[textKey(row.item)] || row;
    });
    return m;
  }

  function find(map, read){
    for(var i = 0; i < read.keys.length; i++) if(map[read.keys[i]]) return map[read.keys[i]];
    return null;
  }

  var api = {clean: clean, checkOk: checkOk, upcEtoA: upcEtoA, readCode: readCode, keyOf: keyOf, index: index, find: find};
  if(typeof module !== 'undefined' && module.exports) module.exports = api; else root.GidcScan = api;
})(this);
