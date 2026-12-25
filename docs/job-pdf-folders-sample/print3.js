const {chromium}=require('playwright');(async()=>{const b=await chromium.launch();const p=await b.newPage();
for(const [h,o] of JSON.parse(process.argv[2])){await p.goto('file:///tmp/samp/html/'+h);await p.waitForTimeout(300);
const ft=await p.getAttribute('meta[name=foot]','content');
await p.pdf({path:o+'.pdf',format:'Letter',printBackground:true,preferCSSPageSize:true,displayHeaderFooter:true,headerTemplate:'<span></span>',
footerTemplate:`<div style="width:100%;margin:0 .5in;border-top:.6px solid #c8c8c8;padding-top:4px;text-align:center;font-family:Helvetica,Arial;font-size:7.5px;color:#444">For More Information, Contact <b style="color:#b5121b">Grinyer Interior Doors &amp; Closets</b> &nbsp;|&nbsp; info@grinyer.ca &nbsp;|&nbsp; 877 566 4052<div style="color:#b5121b">${ft} &nbsp; Page <span class="pageNumber"></span> Of <span class="totalPages"></span></div></div>`});}
await b.close();})();
