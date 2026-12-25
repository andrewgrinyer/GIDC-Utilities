/* job-report-pdf.js: the Initial Measurement and Final Measurement Report
   PDFs (Andrew 25 Dec 2026: "We don't need the photos. We need all of the
   details for everything though."). The same file is in measurement-app/
   and final-measure/ (Cloudflare flattens folders, so each site has its own
   copy); keep them identical.

   jobReportPdf(spec) returns the PDF bytes. Needs window.PDFLib (pdf-lib).
   spec = {
     title, subtitle, tag,                  heading line
     logo: Uint8Array | null,               PNG bytes of the Grinyer logo
     sections: [{heading, pairs: [[label, value, changed]],      a 3 column grid
                 boxes: [{head, right, pairs}],                   one box per door
                 text}],                                          a paragraph
     signatures: [{name, caption}],
     footer: 'Initial Measurement For Estimate 5309. ...'
   }
   Empty values are left out; a changed pair is shaded yellow. */
(function(){
  const W = 612, H = 792, M = 36, BOTTOM = 62;
  const RED = [0.71, 0.07, 0.106], INK = [0.1, 0.1, 0.1], GREY = [0.42, 0.42, 0.42],
        RULE = [0.86, 0.86, 0.86], PANEL = [0.949, 0.949, 0.949], FLAG = [1, 0.953, 0.69], BOX = [0.784, 0.784, 0.784];
  const safe = t => String(t == null ? '' : t).normalize('NFC')
    .replace(/[‘’]/g, "'").replace(/[“”]/g, '"').replace(/[–—]/g, ' ')
    .replace(/·/g, ',').replace(/[^\x20-\x7E\xA0-\xFF]/g, '');
  const blank = v => v == null || (typeof v === 'string' && !v.trim()) || (Array.isArray(v) && !v.length);

  async function jobReportPdf(spec){
    const { PDFDocument, StandardFonts, rgb } = window.PDFLib;
    const C = a => rgb(a[0], a[1], a[2]);
    const pdf = await PDFDocument.create();
    pdf.setTitle(safe(spec.title + (spec.subtitle ? ' ' + spec.subtitle : '')));
    pdf.setAuthor('Grinyer Interior Doors & Closets');
    const F = await pdf.embedFont(StandardFonts.Helvetica), FB = await pdf.embedFont(StandardFonts.HelveticaBold),
          FI = await pdf.embedFont(StandardFonts.TimesRomanItalic);
    let logo = null;
    try{ if(spec.logo) logo = await pdf.embedPng(spec.logo); }catch(e){ logo = null; }
    const wrap = (s, f, sz, w) => {
      const out = [];
      safe(s).split(/\r?\n/).forEach(par => { let line = '';
        par.split(' ').forEach(word => { const t = line ? line + ' ' + word : word;
          if(line && f.widthOfTextAtSize(t, sz) > w){ out.push(line); line = word; } else line = t; });
        out.push(line); });
      return out.length ? out : [''];
    };
    let pg, y;
    const newPage = () => {
      pg = pdf.addPage([W, H]); y = H - M;
      if(logo){ const s = 30 / logo.height; pg.drawImage(logo, {x:M, y:y - 30, width:logo.width * s, height:30}); }
      else pg.drawText('GRINYER', {x:M, y:y - 22, size:20, font:FB, color:C(RED)});
      ['1177 Franklin Blvd', 'Cambridge, ON', '877 566 4052'].forEach((t, i) =>
        pg.drawText(t, {x:W - M - F.widthOfTextAtSize(t, 7), y:y - 7 - i * 9, size:7, font:F, color:C(GREY)}));
      y -= 38;
      pg.drawLine({start:{x:M, y}, end:{x:W - M, y}, thickness:1, color:C(INK)});
      y -= 8;
    };
    const need = h => { if(y - h < BOTTOM) newPage(); };
    const text = (s, x, yy, o) => { o = o || {}; pg.drawText(safe(s), {x, y:yy, size:o.size || 8, font:o.font || F, color:C(o.color || INK)}); };

    newPage();
    // title
    y -= 18;
    text(spec.title, M, y, {size:17, font:FB});
    let tx = M + FB.widthOfTextAtSize(safe(spec.title), 17) + 10;
    if(spec.subtitle){ text(spec.subtitle, tx, y + 1, {size:8, color:GREY}); tx += F.widthOfTextAtSize(safe(spec.subtitle), 8) + 8; }
    if(spec.tag){ const tw = FB.widthOfTextAtSize(safe(spec.tag), 6.5) + 8;
      pg.drawRectangle({x:tx, y:y - 1, width:tw, height:10, borderColor:C(RED), borderWidth:0.8});
      text(spec.tag, tx + 4, y + 1.5, {size:6.5, font:FB, color:RED}); }
    y -= 10;

    // a grid of label and value pairs, three across
    const grid = (pairs, x0, width) => {
      pairs = (pairs || []).filter(p => p && !blank(p[1]));
      const cols = 3, gap = 10, cw = (width - gap * (cols - 1)) / cols, lw = cw * 0.42, vw = cw - lw - 6;
      for(let i = 0; i < pairs.length; i += cols){
        const row = pairs.slice(i, i + cols).map(p => ({k:wrap(String(p[0]).toUpperCase(), FB, 6, lw), v:wrap(Array.isArray(p[1]) ? p[1].join(', ') : p[1], F, 8, vw), ch:!!p[2]}));
        const h = Math.max(...row.map(r => Math.max(r.k.length * 7, r.v.length * 9.5))) + 5;
        need(h);
        row.forEach((r, j) => {
          const x = x0 + j * (cw + gap);
          if(r.ch) pg.drawRectangle({x:x + lw + 2, y:y - h + 2, width:vw + 4, height:h - 2, color:C(FLAG)});
          r.k.forEach((l, n) => text(l, x, y - 8 - n * 7, {size:6, font:FB, color:GREY}));
          r.v.forEach((l, n) => text(l, x + lw + 4, y - 8 - n * 9.5, {size:8}));
          pg.drawLine({start:{x, y:y - h}, end:{x:x + cw, y:y - h}, thickness:0.4, color:C(RULE)});
        });
        y -= h;
      }
    };
    (spec.sections || []).forEach(sec => {
      need(40);
      y -= 12;
      text(sec.heading, M, y, {size:7, font:FB, color:RED});
      y -= 3;
      pg.drawLine({start:{x:M, y}, end:{x:W - M, y}, thickness:0.7, color:C(RED)});
      y -= 2;
      if(sec.pairs) grid(sec.pairs, M, W - 2 * M);
      if(sec.text){ const ls = wrap(sec.text, F, 8.5, W - 2 * M); need(ls.length * 11 + 6); y -= 4;
        ls.forEach(l => { y -= 11; text(l, M, y, {size:8.5}); }); }
      (sec.boxes || []).forEach(b => {
        need(60);
        y -= 7;
        const top = y;
        pg.drawRectangle({x:M, y:y - 15, width:W - 2 * M, height:15, color:C(PANEL)});
        text(b.head, M + 6, y - 10.5, {size:9, font:FB});
        if(b.right) text(b.right, W - M - 6 - F.widthOfTextAtSize(safe(b.right), 7), y - 10, {size:7, color:GREY});
        y -= 15;
        const startPage = pg;
        grid(b.pairs, M + 6, W - 2 * M - 12);
        y -= 4;
        if(pg === startPage) pg.drawRectangle({x:M, y, width:W - 2 * M, height:top - y, borderColor:C(BOX), borderWidth:0.6});
      });
    });
    if(spec.signatures && spec.signatures.length){
      need(60); y -= 40;
      const sw = (W - 2 * M - 30) / 2;
      spec.signatures.forEach((s, i) => { const x = M + i * (sw + 30);
        if(s.name) text(s.name, x + 4, y + 6, {size:16, font:FI, color:[0.078, 0.129, 0.239]});
        pg.drawLine({start:{x, y}, end:{x:x + sw, y}, thickness:0.8, color:C(INK)});
        text(s.caption || '', x, y - 10, {size:7, color:GREY}); });
      y -= 16;
    }
    // footer on every page
    const pages = pdf.getPages();
    pages.forEach((p, i) => {
      p.drawLine({start:{x:M, y:44}, end:{x:W - M, y:44}, thickness:0.5, color:C(BOX)});
      const a = 'For More Information, Contact ', b = 'Grinyer Interior Doors & Closets', c = '  |  info@grinyer.ca  |  877 566 4052';
      const tw = F.widthOfTextAtSize(a, 6.5) + FB.widthOfTextAtSize(b, 6.5) + F.widthOfTextAtSize(c, 6.5);
      let x = (W - tw) / 2;
      p.drawText(a, {x, y:35, size:6.5, font:F, color:C(INK)}); x += F.widthOfTextAtSize(a, 6.5);
      p.drawText(b, {x, y:35, size:6.5, font:FB, color:C(RED)}); x += FB.widthOfTextAtSize(b, 6.5);
      p.drawText(c, {x, y:35, size:6.5, font:F, color:C(INK)});
      const f = safe((spec.footer || '') + '   Page ' + (i + 1) + ' Of ' + pages.length);
      p.drawText(f, {x:(W - F.widthOfTextAtSize(f, 6.5)) / 2, y:26, size:6.5, font:F, color:C(RED)});
    });
    return await pdf.save();
  }
  window.jobReportPdf = jobReportPdf;
})();
