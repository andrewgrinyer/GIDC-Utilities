const { chromium } = require('playwright');
(async()=>{
  const b=await chromium.launch(); const p=await b.newPage({viewport:{width:1500,height:900},deviceScaleFactor:2});
  const base='file:///home/user/gidc-utilities/docs/order-page-mockup/index.html';
  const out='/mnt/project-files/order-page-mockup/';
  const list=[['order-5208','1-order-page-hand-5208'],['pick-5208','2-pick-hardware-hand-5208'],['order-5205','3-order-page-ashnaei-5205-bypass'],['pick-5205-wrong','4-pick-hardware-wrong-colour-scan']];
  p.on('console',m=>console.log('console',m.text())); p.on('pageerror',e=>console.log('ERR',e.message));
  for(const [h,n] of list){ await p.goto(base+'#'+h); await p.reload(); await p.waitForTimeout(300); await p.screenshot({path:out+n+'.png',fullPage:true}); }
  await b.close();
})();
