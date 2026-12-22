// Builds ../Clean_Order_PDF.html: app.html with pdf.js 3.11.174 (legacy) and
// pdf-lib 1.17.1 inside it, so the file works offline with nothing to load.
//   node build.js /path/to/pdfjs-dist/package /path/to/pdf-lib/package
const fs = require('fs'), path = require('path');
const [pj, pl] = process.argv.slice(2);
const read = f => { const t = fs.readFileSync(f, 'utf8'); if(/<\/script/i.test(t)) throw new Error(f + ' would end the page script'); return t; };
let h = fs.readFileSync(path.join(__dirname, 'app.html'), 'utf8');
const put = (k, v) => { if(h.split(k).length !== 2) throw new Error(k); h = h.replace(k, () => v); };
put('/*PDFJS*/', read(path.join(pj, 'legacy/build/pdf.min.js')));
put('/*PDFLIB*/', read(path.join(pl, 'dist/pdf-lib.min.js')));
put('/*PDFJS_WORKER*/', read(path.join(pj, 'legacy/build/pdf.worker.min.js')));
fs.writeFileSync(path.join(__dirname, '..', 'Clean_Order_PDF.html'), h);
console.log('wrote Clean_Order_PDF.html', (h.length / 1048576).toFixed(1) + ' MB');
