/*
  GIDC production stickers (Cutting, Tools 3.67, Andrew 21 Dec 2026)

  Prints the job's production stickers from the Cutting screen, on the shop's
  Brother QL-810Wc, 1.1 x 3.5 inch labels (Andrew). One sticker per page.

  Door sticker barcode = Access DoorOrderPanelID (unchanged, so stickers
                         already printed keep scanning on Cutting, Finishing
                         and Packing).
  Trim sticker barcode = Access DoorOrderID plus a letter Access has no field
                         for (kept in Supabase, sql/cut-stickers.sql):
                           L bump stop left, R bump stop right,
                           V valance, F floor strip.
  Barcodes are Code 128.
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

  // Code 128 B (printable ASCII). Returns run widths, bar first.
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

  // SVG barcode with a 10 module quiet zone each side; stretches to its box.
  function barcodeSvg(text) {
    var runs = code128(String(text));
    var mods = runs.reduce(function (a, b) { return a + b; }, 0) + 20;
    var x = 10, bars = '';
    for (var i = 0; i < runs.length; i++) {
      if (i % 2 === 0) bars += '<rect x="' + x + '" y="0" width="' + runs[i] + '" height="1"/>';
      x += runs[i];
    }
    return '<svg class="bc" viewBox="0 0 ' + mods + ' 1" preserveAspectRatio="none" shape-rendering="crispEdges">' + bars + '</svg>';
  }

  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"]/g, function (c) { return {'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;'}[c]; }); }
  function num(v) { if (v == null || v === '' || isNaN(Number(v))) return ''; return String(Math.round(Number(v) * 1000) / 1000); }

  var TRIM = { V: 'Valance', L: 'Bump Stop Left', R: 'Bump Stop Right', F: 'Floor Strip', T: 'Bifold Track' };
  var BIG = { V: 'VAL', L: 'BS L', R: 'BS R', F: 'FS' };

  /* the label, 3.5 x 1.1 inch */
  var CSS =
    '.stk{width:3.5in;height:1.1in;position:relative;overflow:hidden;font-family:Arial,Helvetica,sans-serif;font-size:8pt;color:#000;background:#fff;box-sizing:border-box;line-height:1.15}' +
    '.stk .t{position:absolute;left:.2in;top:.05in;max-width:1.55in}.stk .nm{font-size:11pt;font-weight:700;white-space:nowrap;overflow:hidden}.stk .nm.long{font-size:8.5pt}.stk .nm.longer{font-size:7pt}' +
    '.stk .t div{white-space:nowrap;overflow:hidden;text-overflow:ellipsis}' +
    '.stk .r{position:absolute;right:.2in;top:.06in;width:1.4in;display:flex;justify-content:space-between;white-space:nowrap}' +
    '.stk .m{position:absolute;left:1.45in;right:.2in;top:.21in;line-height:1.1;display:flex;flex-direction:column;align-items:flex-end;white-space:nowrap;overflow:hidden}' +
    '.stk .m .col{font-size:11pt;font-weight:700}' +
    '.stk .part{font-weight:700;font-size:9pt}' +
    '.stk .b{position:absolute;left:.2in;top:.55in;width:1.9in;height:.27in}.stk .b .bc{display:block;width:100%;height:100%}' +
    '.stk .big{position:absolute;right:.2in;top:.6in;font-size:16pt;font-weight:700;white-space:nowrap}' +
    '.stk.trim .big{font-size:14pt;top:.62in}.stk.track .big{font-size:20pt;top:.55in}.stk .big small{font-size:7pt;font-weight:400;margin-left:.04in;vertical-align:top}' +
    '.stk .f{position:absolute;left:.2in;right:.2in;bottom:.11in;display:flex;justify-content:space-between;white-space:nowrap}';

  // s = {kind:'door'|'trim', part, code, client, order, openings, location,
  //      type, style, core, colour, big, doorOf, panelOf, size, opening}
  function sticker(s) {
    var right = '<div class="r"><span>Order: ' + esc(s.order) + '</span><span>Openings ' + esc(s.openings) + '</span></div>';
    var mid = s.kind === 'door'
      ? '<div class="m"><span>' + esc(s.style) + ' ' + esc(s.core) + '</span><span class="col">' + esc(s.colour) + '</span></div>'
      : '<div class="m"><span class="part">' + esc(TRIM[s.part] || 'Trim') + '</span><span class="col">' + esc(s.colour) + '</span></div>';
    var foot = s.kind === 'door'
      ? '<div class="f"><span>Door: ' + esc(s.doorOf) + '</span><span>Panel: ' + esc(s.panelOf) + '</span><span>' + esc(s.size) + '</span></div>'
      : '<div class="f"><span>Opening ' + esc(s.opening) + '</span><span>' + esc(s.size) + '</span></div>';
    return '<div class="stk ' + esc(s.kind) + '">' +
      '<div class="t"><div class="nm' + (String(s.client || '').length > 19 ? ' longer' : String(s.client || '').length > 15 ? ' long' : '') + '">' + esc(s.client) + '</div><div>' + esc(s.location) + '</div><div>' + esc(s.type) + '</div></div>' +
      right + mid + '<div class="b">' + barcodeSvg(s.code) + '</div>' +
      '<div class="big">' + esc(s.big) + (s.rtr ? '<small>RTR</small>' : '') + '</div>' + foot + '</div>';
  }

  // Print a whole document through a hidden frame.
  function printDoc(title, css, body, done) {
    var old = document.getElementById('stkprint'); if (old) old.remove();
    var f = document.createElement('iframe');
    f.id = 'stkprint'; f.style.cssText = 'position:fixed;right:0;bottom:0;width:0;height:0;border:0';
    document.body.appendChild(f);
    var doc = f.contentWindow.document;
    doc.open();
    doc.write('<!doctype html><html><head><meta charset="utf-8"><title>' + esc(title) + '</title><style>' + css + '</style></head><body>' + body + '</body></html>');
    doc.close();
    setTimeout(function () { f.contentWindow.focus(); f.contentWindow.print(); if (done) setTimeout(done, 400); }, 300);
  }
  var LABEL_CSS = '@page{size:3.5in 1.1in;margin:0}html,body{margin:0;padding:0}';
  // Andrew 23 Dec: a whole production day, one print job per order, so the
  // printer (Auto Cut off, Cut at End on) cuts between jobs, not between doors.
  function printJobs(jobs, done) {
    var i = 0;
    (function next() {
      if (i >= jobs.length) { if (done) done(); return; }
      var j = jobs[i++];
      window.GIDC_STICKERS.printDoc(j.title, j.css, j.body, next);
    })();
  }
  function stickerJob(title, list) {
    return { title: title, css: LABEL_CSS + CSS + '.stk{page-break-after:always;break-after:page}.stk:last-child{page-break-after:auto;break-after:auto}', body: list.map(sticker).join('') };
  }
  // One sticker per label.
  function print(list) {
    var j = stickerJob('Stickers', list); window.GIDC_STICKERS.printDoc(j.title, j.css, j.body);
  }

  window.GIDC_STICKERS = { code128: code128, barcodeSvg: barcodeSvg, sticker: sticker, print: print, printDoc: printDoc, printJobs: printJobs, stickerJob: stickerJob, esc: esc, CSS: CSS, TRIM: TRIM, BIG: BIG, num: num };
})();
