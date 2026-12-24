// Phase 1 jamb installs on the production board (Tools 3.142, 24 Dec 2026): PHASE 1 JAMBS tag, never red.
const {chromium}=require('playwright');
const path=require('path');const fs=require('fs');
const root='/home/user/gidc-utilities/tools-site';
function mk(){ // sample data like the real thing, Monday 14 Dec 2026 week
  const names=["McMurray, Jan","Harrison, Paul","SFD Major Moore, 17547","SFD Gomez, 8336","SFD Koppenwallner, 8880","CIN Whitehouse, 5531","CIN Ault, 3036","CIN Ramji, 6851","SFD Sukienik, 3460","Cavalcanti, Roberta","CIN Morton, 6558","CIN Schultz, 309","Baker, Michelle","Coyne, Susan","Sampagna, Nicole","Somer, Lucy","SFD Rudolph, 188","CIN Staubach, 713"];
  const cols=[["Extra White",""],["Extra White",""],["Pure White",""],["Alabaster",""],["Custom","SW 7101"]];
  let seed=3;const rnd=()=>{seed=(seed*9301+49297)%233280;return seed/233280};
  const L=[];const days=['2026-12-14','2026-12-15','2026-12-16','2026-12-17','2026-12-21','2026-12-22','2026-12-23'];
  const counts={cut:[12,6,2,0,9,3,0],prime:[5,4,5,2,1,8,3],paint:[5,4,5,2,1,8,3],package:[1,1,1,2,0,0,0]};
  for(const st of ['cut','prime','paint','package']) days.forEach((d,i)=>{for(let k=0;k<counts[st][i];k++){const n=names[Math.floor(rnd()*names.length)];const c=cols[Math.floor(rnd()*cols.length)];const doors=[1,2,2,3,4,6,8,12][Math.floor(rnd()*8)];
    L.push({step:st,day:d,access_order_id:5000+k*7+i,order_no:String(5000+k*7+i),client:n,colour:c[0],colour_code:c[1],panels:doors+Math.floor(rnd()*3),doors,install_date:rnd()<.3?'2026-12-17':null,order_doors:12,doors_ready:rnd()<.5?12:3,order_status:['In Production','To Be Ordered','Order Sent','On Hold','Received to Warehouse'][Math.floor(rnd()*5)],doors_done:i==0?[0,doors,Math.floor(doors/2)][Math.floor(rnd()*3)]:0,sales_date:'2026-09-01'})}});
  L.sort((a,b)=>(a.day+a.step+a.colour).localeCompare(b.day+b.step+b.colour));
  const I=[];const trucks=['GMC 1','GMC 2','Ford','Muffin'];let id=1;
  ['2026-12-14','2026-12-15','2026-12-16','2026-12-17','2026-12-18','2026-12-21','2026-12-22','2026-12-23'].forEach(d=>trucks.forEach(t=>{const k=Math.floor(rnd()*3);const hrs=['08:00','08:30','11:00','13:00','14:30'];for(let j=0;j<k;j++)I.push({appt_id:id++,truck:t,kind:rnd()<.15?'Revisit':'Install',starts_at:d+'T'+hrs[j*2]+':00',client:names[Math.floor(rnd()*names.length)].replace(/^(SFD|CIN) /,''),town:['Oakville','Mississauga','Toronto','Milton'][Math.floor(rnd()*4)],doors:[2,4,6,10][Math.floor(rnd()*4)],what:'',order_id:77,doors_ready:rnd()<.5?4:1,order_status:['Install Booked','Revisit/Repair Booked','Received to Warehouse'][Math.floor(rnd()*3)]})}));
  // Phase 1 jamb installs booked as a Revisit with the marker (24 Dec), doors not ready
  I.push({appt_id:9001,truck:'GMC 1',kind:'Revisit',starts_at:'2026-12-15T08:00:00',client:'Sample, Jamb Job',town:'Caledon',doors:8,what:'[Phase 1 Jambs] 6 openings',order_id:88,order_doors:8,doors_ready:0,order_status:'Revisit/Repair Booked'});
  I.push({appt_id:9002,truck:'Ford',kind:'Revisit',starts_at:'2026-12-16T08:00:00',client:'Second, Jamb Job',town:'Milton',doors:4,what:'[phase 1 jambs]',order_id:89,order_doors:4,doors_ready:0,order_status:'To Be Ordered'});
  I.sort((a,b)=>a.starts_at.localeCompare(b.starts_at));
  return {L,I};
}
(async()=>{
  const b=await chromium.launch();
  for(const [w,h,f] of [[1920,1080,'board-phase1.png']]){
    const p=await b.newPage({viewport:{width:w,height:h},deviceScaleFactor:2});
    p.on('pageerror',e=>console.log('PAGEERR',e.message));p.on('console',m=>{if(m.type()==='error')console.log('CONSOLE',m.text())});
    await p.route('**/*',r=>{const u=new URL(r.request().url());if(u.pathname==='/gate.js'||u.pathname==='/guard.js')return r.fulfill({body:'',contentType:'text/javascript'});
      const fp=path.join(root,u.pathname.endsWith('/')?u.pathname+'index.html':u.pathname);return fs.existsSync(fp)?r.fulfill({path:fp}):r.fulfill({status:404,body:''})});
    await p.clock.install({time:new Date('2026-12-14T10:42:00')});
    await p.goto('http://tools.test/board/?sample');
    const {L,I}=mk();
    await p.evaluate(([L,I])=>GIDCBoard.draw({revision:5,changed_at:'2026-12-14T15:41:00Z',last_seen:new Date().toISOString(),trucks:['GMC 1','GMC 2','Ford','Muffin']},L,I),[L,I]);
    await p.clock.runFor(1500);
    const info=await p.evaluate(()=>({f:[...document.querySelectorAll('#prod section')].map(s=>s.style.getPropertyValue('--f')).join(','),fi:document.getElementById('igrid').style.getPropertyValue('--fi'),over:[...document.querySelectorAll('.blk,.ic')].filter(b=>b.scrollHeight>b.clientHeight+1).length,rows:document.querySelectorAll('.r').length,bodyOver:document.body.scrollHeight>innerHeight}));
    console.log(f,JSON.stringify(info));
    await p.screenshot({path:'/tmp/boardtest/'+f});
    await p.close();
  }
  await b.close();
})();
