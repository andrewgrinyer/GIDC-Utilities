/*
  GIDC production stickers (Cutting, Andrew 21 Dec 2026)

  Draws the door and trim stickers the Access front end prints today, from
  the cut schedule data, with a Code 128 barcode.

  Door sticker barcode   = Access DoorOrderPanelID (unchanged, old stickers
                           keep scanning on Cutting, Finishing and Packing).
  Trim sticker barcode   = Access DoorOrderID plus a letter that Access has
                           no field for, so the scan is kept in Supabase:
                             L = bump stop left, R = bump stop right,
                             V = valance, F = floor strip.
                           A bare DoorOrderID (old stickers) still counts as
                           any one trim piece, as today.
*/
(function () {
  // Code 128 bar patterns, 0..106 (106 = stop, with its extra bar)
  var P = ('212222 222122 222221 121223 121322 131222 122213 122312 132212 221213 ' +
    '221312 231212 112232 122132 122231 113222 123122 123221 223211 221132 ' +
    '221231 213212 223112 312131 311222 321122 321221 312212 322112 322211 ' +
    '212123 212321 232121 111323 131123 131321 112313 132113 132311 211313 ' +
    '231113 231311 112133 112331 132131 113123 113321 133121 313121 211331 ' +
    '231131 213113 213311 213131 311123 311321 331121 312113 312311 332111 ' +
    '314111 221411 431111 111224 111422 121124 121421 141122 141221 112214 ' +
    '112412 122114 122411 142112 142211 241211 221114 413111 241112 134111 ' +
    '111242 121142 121241 114212 124112 124211 411212 421112 421211 212141 ' +
    '214121 412121 111143 111341 131141 114113 114311 411113 411311 113141 ' +
    '114131 311141 411131 211412 211214 211232 2331112').split(' ');

  // Code 128 B (any printable ASCII). Returns the run widths, bar first.
  function code128(text) {
    var codes = [104], sum = 104;
    for (var i = 0; i < text.length; i++) {
      var c = text.charCodeAt(i) - 32;
      if (c < 0 || c > 94) c = 0;
      codes.push(c); sum += c * (i + 1);
    }
    codes.push(sum % 103); codes.push(106);
    return codes.map(function (c) { return P[c]; }).join('').split('').map(Number);
  }

  // SVG barcode. w/h in any CSS unit-free user space; quiet zone included.
  function barcodeSvg(text, w, h) {
    var runs = code128(String(text));
    var mods = runs.reduce(function (a, b) { return a + b; }, 0) + 20;
    var x = 10, bars = '';
    for (var i = 0; i < runs.length; i++) {
      if (i % 2 === 0) bars += '<rect x="' + x + '" y="0" width="' + runs[i] + '" height="1"/>';
      x += runs[i];
    }
    return '<svg class="bc" viewBox="0 0 ' + mods + ' 1" preserveAspectRatio="none" width="' + w + '" height="' + h +
      '" shape-rendering="crispEdges">' + bars + '</svg>';
  }

  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"]/g, function (c) { return {'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;'}[c]; }); }
  function num(v) { if (v == null || v === '') return ''; var n = Math.round(Number(v) * 1000) / 1000; return String(n); }

  var TRIM = { L: 'Bump Stop Left', R: 'Bump Stop Right', V: 'Valance', F: 'Floor Strip' };

  // One sticker. s = {kind:'door'|'trim', part, code, client, jobNo, order,
  // openings, location, type, style, core, colour, big, doorOf, panelOf, size}
  function sticker(s) {
    var right = '<div class="r"><div><span>Order:</span><b>' + esc(s.order) + '</b></div>' +
      '<div><span>Openings</span><b>' + esc(s.openings) + '</b></div></div>';
    var mid = s.kind === 'door'
      ? '<div class="m"><span>' + esc(s.style) + ' ' + esc(s.core) + '</span><span>' + esc(s.colour) + '</span></div>'
      : '<div class="m"><span class="part">' + esc(TRIM[s.part] || 'Valance and Bump Stops') + '</span><span>' + esc(s.colour) + '</span></div>';
    var foot = s.kind === 'door'
      ? '<div class="f"><span>Door: ' + esc(s.doorOf) + '</span><span>Panel: ' + esc(s.panelOf) + '</span><span>' + esc(s.size) + '</span></div>'
      : '<div class="f"><span>Opening ' + esc(s.opening) + '</span><span>' + esc(s.size) + '</span></div>';
    return '<div class="stk ' + esc(s.kind) + '">' +
      '<div class="t"><div class="nm">' + esc(s.client) + ' ' + esc(s.jobNo) + '</div><div>' + esc(s.location) + '</div><div>' + esc(s.type) + '</div></div>' +
      right + mid +
      '<div class="b">' + barcodeSvg(s.code, '100%', '100%') + '<div class="code">' + esc(s.code) + '</div></div>' +
      '<div class="big">' + esc(s.big) + '</div>' + foot + '</div>';
  }

  window.GIDC_STICKERS = { code128: code128, barcodeSvg: barcodeSvg, sticker: sticker, TRIM: TRIM, num: num };
})();
