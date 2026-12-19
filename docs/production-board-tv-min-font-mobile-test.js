// Reproduce a TV browser that will not draw text below MINF css px.
const {chromium}=require('playwright');const fs=require('fs');const path=require('path');
const root='/home/user/gidc-utilities/tools-site';
const MINF=+(process.env.MINF||8), W=+(process.env.W||960), H=+(process.env.H||540), TAG=process.env.TAG||'m';
const base=fs.readFileSync('/tmp/pbtest/base.js','utf8');const mk=eval('('+base.match(/function mk\(\)\{[\s\S]*?\n\}/)[0]+')');
(async()=>{
  const dir=fs.mkdtempSync('/tmp/pbud-');fs.mkdirSync(dir+'/Default');
  fs.writeFileSync(dir+'/Default/Preferences',JSON.stringify({webkit:{webprefs:{minimum_font_size:MINF,minimum_logical_font_size:MINF}}}));
  const ctx=await chromium.launchPersistentContext(dir,{executablePath:'/opt/pw-browsers/chromium-1243/chrome-linux64/chrome',args:['--headless=new'],viewport:{width:W,height:H},deviceScaleFactor:2,isMobile:true,userAgent:'Mozilla/5.0 (Linux; Android 9; AFTMM) Silk/120 Chrome/120'});
  const p=ctx.pages()[0]||await ctx.newPage();
  p.on('pageerror',e=>console.log('PAGEERR',e.message));
  await p.route('**/*',r=>{const u=new URL(r.request().url());if(u.pathname==='/gate.js'||u.pathname==='/guard.js')return r.fulfill({body:'',contentType:'text/javascript'});
    const fp=path.join(root,u.pathname.endsWith('/')?u.pathname+'index.html':u.pathname);return fs.existsSync(fp)?r.fulfill({path:fp}):r.fulfill({status:404,body:''})});
  await p.clock.install({time:new Date('2026-12-14T10:42:00')});
  await p.goto('http://tools.test/board/?sample');
  const {L,I}=mk();
  await p.evaluate(([L,I])=>GIDCBoard.draw({revision:5,changed_at:'2026-12-14T15:41:00Z',last_seen:new Date().toISOString(),trucks:['GMC 1','GMC 2','Ford','Muffin']},L,I),[L,I]);
  await p.clock.runFor(1500);
  const info=await p.evaluate(()=>{const sel=s=>[...document.querySelectorAll(s)];
    const cut=s=>sel(s).filter(b=>b.scrollWidth>b.clientWidth+1).length;
    return {iw:innerWidth,ih:innerHeight,minProbe:(()=>{const t=document.createElement('span');t.style.fontSize='4px';t.textContent='MMMMMMMMMM';document.body.appendChild(t);const a=t.getBoundingClientRect().width;t.style.fontSize='40px';const b=t.getBoundingClientRect().width;t.remove();return (a/(b/10)).toFixed(2)})(),
      f:getComputedStyle(document.querySelector('#prod section')).getPropertyValue('--f'),cls:document.documentElement.className,
      overV:sel('#prod section,.ic').filter(b=>b.scrollHeight>b.clientHeight+1).length,
      cutNo:cut('.r .no'),cutOs:cut('.os'),cutS:cut('.r .s'),cutTm:cut('.job .tm'),cutName:cut('.r b')}});
  console.log(TAG,JSON.stringify(info));
  await p.screenshot({path:'/tmp/boardtest/'+TAG+'.png'});
  await ctx.close();
})();
