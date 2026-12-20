const { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1180, height: 820 }, deviceScaleFactor: 2 });
  const names = { sand: '1-sanding-tab', paint: '2-prime-and-paint-tab', qc: '3-qc-tab' };
  for (const t of Object.keys(names)) {
    await p.goto('file://' + process.argv[2] + '#' + t); await p.reload(); await p.waitForTimeout(300);
    await p.screenshot({ path: '/mnt/project-files/finishing-screen/' + names[t] + '-mockup.png' });
  }
  await b.close();
})();
