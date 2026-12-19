const { chromium } = require('playwright');
(async()=>{const b=await chromium.launch();const p=await b.newPage({viewport:{width:816,height:1056},deviceScaleFactor:2});
await p.goto('file:///tmp/bawork/page.html');await p.waitForTimeout(300);
await p.pdf({path:'/tmp/bawork/sample.pdf',format:'Letter',printBackground:true});
await p.screenshot({path:'/tmp/bawork/sample.png',fullPage:false});await b.close();})();
