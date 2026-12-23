const { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1180, height: 820 }, deviceScaleFactor: 2 });
  const names = { load: '1-loading-mockup', check: '2-check-scan-mockup', wrong: '3-wrong-pallet-mockup' };
  for (const t of Object.keys(names)) {
    await p.goto('file://' + process.argv[2] + '#' + t); await p.reload(); await p.waitForTimeout(300);
    await p.screenshot({ path: process.argv[3] + '/' + names[t] + '.png' });
  }
  await b.close();
})();
