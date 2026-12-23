const { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch(); const fs=require('fs');
  for (const f of process.argv.slice(2)) {
    const [file,w,h,scale] = f.split(':');
    const p = await b.newPage({ viewport: { width: +w, height: +h }, deviceScaleFactor: +(scale||1) });
    await p.goto('file:///tmp/mock/' + file); await p.waitForTimeout(300);
    await p.screenshot({ path: '/tmp/mock/' + file.replace(/\.\w+$/, '.png') });
  }
  await b.close();
})();
