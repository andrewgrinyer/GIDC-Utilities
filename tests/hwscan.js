// Tools 3.94 Hardware Scan Test: hand scanner, typed, taught and phone camera
// (fake camera showing a UPC-A). Sign in and Supabase are stood in for.
//   node tests/hwscan.js        needs ffmpeg
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path=require('path'), fs=require('fs');
const ROOT=path.join(__dirname,'..','tools-site');
const { execFileSync } = require('child_process'), os=require('os');
const TMP=fs.mkdtempSync(path.join(os.tmpdir(),'hwscan-'));
execFileSync('node',[path.join(__dirname,'hwscan-barcode.js'),'036000291452',path.join(TMP,'upc.pgm')]);
execFileSync('ffmpeg',['-loglevel','error','-y','-loop','1','-i',path.join(TMP,'upc.pgm'),'-t','4','-r','10','-pix_fmt','yuv420p',path.join(TMP,'upc.y4m')]);
(async()=>{
  const b = await chromium.launch({args:['--use-fake-ui-for-media-stream','--use-fake-device-for-media-stream','--use-file-for-fake-video-capture='+path.join(TMP,'upc.y4m')]});
  const ctx = await b.newContext({viewport:{width:430,height:900}, permissions:['camera']});
  const page = await ctx.newPage();
  const taught=[]; let fails=0;
  const ok=(n,c)=>{console.log((c?'PASS ':'FAIL ')+n); if(!c) fails++;};
  page.on('console', m=>{ if(m.type()==='error') console.log('console:', m.text()); });
  page.on('pageerror', e=>console.log('pageerror', e.message));
  await page.route('**/*', async r=>{
    const u=new URL(r.request().url());
    if(u.pathname==='/gate.js') return r.fulfill({contentType:'text/javascript', body:`window.GIDCAuth={load(){},whoami(){return Promise.resolve({name:'Test',role:'admin'})},mayOpen(){return true},
      headers(j){return j?{'Content-Type':'application/json'}:{}}, api(p,o){return fetch('https://sb.test'+p,o)}};`});
    if(u.pathname==='/guard.js') return r.fulfill({contentType:'text/javascript', body:''});
    if(u.host==='sb.test'){
      const m=r.request().method();
      if(m==='GET') return r.fulfill({contentType:'application/json', body:JSON.stringify(taught)});
      if(m==='POST'){ const row=JSON.parse(r.request().postData()); row.learned_name='Test'; row.learned_at=new Date().toISOString();
        const i=taught.findIndex(t=>t.code===row.code); if(i>=0) taught[i]=row; else taught.unshift(row);
        return r.fulfill({status:201, contentType:'application/json', body:JSON.stringify([row])}); }
      if(m==='DELETE'){ const c=decodeURIComponent(u.search.split('eq.')[1]); taught.splice(taught.findIndex(t=>t.code===c),1); return r.fulfill({status:204, body:''}); }
    }
    if(u.pathname==='/hwscan/schlage-codes.json') return r.fulfill({contentType:'application/json', body:JSON.stringify({updated:'test', codes:[
      {upc:'012345678905', item:'F10 LAT 619 COL', handle_style:'R - Latitude Collins', function_name:'Passage', finish:'Satin Nickel', pack:'Box Pack'}]})});
    let p=u.pathname; if(p.endsWith('/')) p+='index.html';
    const f=path.join(ROOT,p);
    if(fs.existsSync(f)) return r.fulfill({path:f});
    return r.fulfill({status:404, body:''});
  });
  await page.goto('http://localhost:9/hwscan/');
  await page.waitForTimeout(500);
  ok('lists line', (await page.textContent('#lists')).includes('1 official'));
  // hand scanner with Enter
  await page.keyboard.type('036000291452', {delay:4}); await page.keyboard.press('Enter');
  await page.waitForTimeout(200);
  let v=await page.textContent('.verdict'); ok('scanner unknown -> Not Known', v.startsWith('Not Known'));
  ok('read by hand scanner', (await page.textContent('#result')).includes('Hand Scanner'));
  ok('check digit correct', (await page.textContent('#result')).includes('Correct'));
  await page.screenshot({path:TMP+'/1-not-known.png', fullPage:true});
  await page.click('#teachBtn');
  await page.selectOption('#tStyle','R - Bowery Upland'); await page.selectOption('#tFunc','Privacy'); await page.selectOption('#tFin','Matte Black');
  await page.screenshot({path:TMP+'/2-teach.png', fullPage:true});
  await page.click('#tSave'); await page.waitForTimeout(300);
  v=await page.textContent('.verdict'); ok('after teach -> Taught', v.startsWith('Taught Code'));
  ok('taught saved as Box Pack', taught[0].pack==='Box Pack' && taught[0].code==='G:00036000291452');
  ok('log has 1 row', (await page.$$('#log tr')).length===2);
  // official via 13 digit EAN form, scanner no Enter
  await page.keyboard.type('0012345678905', {delay:4}); await page.waitForTimeout(400);
  v=await page.textContent('.verdict'); ok('official via 13 digits, no Enter -> Identified', v.startsWith('Identified'));
  ok('shows Latitude Collins', (await page.textContent('#result')).includes('R - Latitude Collins'));
  await page.screenshot({path:TMP+'/3-identified.png', fullPage:true});
  // slow human typing without Enter is ignored
  const before=(await page.$$('#log tr')).length;
  await page.keyboard.type('123456789', {delay:120}); await page.waitForTimeout(400);
  ok('slow typing without Enter ignored', (await page.$$('#log tr')).length===before);
  // wrong check digit
  await page.keyboard.type('036000291453', {delay:4}); await page.keyboard.press('Enter'); await page.waitForTimeout(200);
  ok('wrong check digit flagged', (await page.textContent('#result')).includes('misread'));
  // typed item number
  await page.fill('#typed','f10 lat 619 col'); await page.click('#typedGo'); await page.waitForTimeout(200);
  ok('item number typed -> Identified', (await page.textContent('.verdict')).startsWith('Identified'));
  // camera
  await page.click('#camBtn'); await page.waitForTimeout(6000);
  const res=await page.textContent('#result');
  ok('camera read UPC-A -> Taught', res.includes('Taught Code') && res.includes('Phone Camera') && res.includes('UPC-A'));
  console.log(res.slice(0,300));
  await page.screenshot({path:TMP+'/4-camera.png'});
  await page.click('#camBtn');
  console.log(fails?fails+' FAILED':'ALL PASS');
  await b.close(); fs.rmSync(TMP,{recursive:true,force:true}); process.exit(fails?1:0);
})();
