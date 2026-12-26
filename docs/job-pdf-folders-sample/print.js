const {chromium}=require('playwright');(async()=>{const b=await chromium.launch();const p=await b.newPage({viewport:{width:816,height:1056},deviceScaleFactor:2});
for(const [h,o] of JSON.parse(process.argv[2])){await p.goto('file:///tmp/samp/html/'+h);await p.waitForTimeout(300);await p.pdf({path:o+'.pdf',format:'Letter',printBackground:true});await p.screenshot({path:o+'.png'});}
await b.close();})();
