const {chromium}=require('playwright');const fs=require('fs');const path=require('path');
const root='/home/user/gidc-utilities/tools-site';
const PAGE=process.argv[2]||'board', OUT=process.argv[3]||'/tmp/sd/board.png';
function mk(){
  const names=['Patel','Henderson','MacLeod','Nguyen','Kowalski','Bernard','Singh','O\'Brien','Fischer','Tremblay','Lopez','Wright','Campbell','Rossi','Murray','Chen','Dubois','Grant','Bell','Hughes','Olsen','Rahman','Steele','Ward','Doyle','Kerr','Lam','Moreau','Parker','Quinn'];
  const cols=[['Extra White','SW 7006'],['Pure White','SW 7005'],['Alabaster','SW 7008'],['Chantilly Lace','OC-65']];
  const days=['2026-12-14','2026-12-15','2026-12-16','2026-12-17','2026-12-21','2026-12-22','2026-12-23','2026-12-24'];
  const L=[];let no=5100;let ni=0;
  const add=(day,step,o)=>L.push({day,step,colour:o.c[0],colour_code:o.c[1],sales_date:'2026-11-20',order_no:String(o.no),client:o.name,access_order_id:o.no,panels:o.p,doors:o.d,doors_done:step==='cut'&&day<'2026-12-16'?o.d:0,order_status:o.st,install_date:o.inst||null,order_doors:o.d,doors_ready:0});
  const mkO=()=>({no:no++,name:names[ni++%names.length],c:cols[ni%cols.length],p:4+ni%9,d:2+ni%6,st:['In Production','Order Sent','Received to Warehouse','In Production'][ni%4]});
  // normal orders: cut day i, prime i+1, paint i+2, package i+3
  for(let k=0;k<14;k++){const o=mkO();const s=k%6;['cut','prime','paint','package'].forEach((st,j)=>{const di=s+j;if(days[di])add(days[di],st,o);});}
  // same day: cut and paint Wed
  let o=mkO();o.name='Henderson Rush';add('2026-12-16','cut',o);add('2026-12-16','prime',o);add('2026-12-16','paint',o);add('2026-12-17','package',o);
  o=mkO();o.name='Kowalski';add('2026-12-15','cut',o);add('2026-12-16','prime',o);add('2026-12-17','paint',o);add('2026-12-17','package',o);
  o=mkO();o.name='Tremblay';add('2026-12-14','cut',o);add('2026-12-15','prime',o);add('2026-12-15','paint',o);add('2026-12-15','package',o);
  o=mkO();o.name='Murray';add('2026-12-21','cut',o);add('2026-12-22','prime',o);add('2026-12-22','paint',o);add('2026-12-23','package',o);
  const I=[];const trucks=['GMC 1','GMC 2','Ford','Muffin'];
  for(let k=0;k<16;k++){const d=days[k%8];I.push({starts_at:d+'T'+String(8+k%4*2).padStart(2,'0')+':00:00',truck:trucks[k%4],client:names[(k*7)%names.length],town:['Barrie','Innisfil','Orillia','Newmarket'][k%4],doors:3+k%5,what:'Install',kind:'Install',access_order_id:4000+k,order_status:'Install Booked',order_doors:3,doors_ready:3});}
  return {L,I};
}
(async()=>{
  const b=await chromium.launch();const p=await b.newPage({viewport:{width:1920,height:1080},deviceScaleFactor:2});
  p.on('pageerror',e=>console.log('PAGEERR',e.message));
  await p.route('**/*',r=>{const u=new URL(r.request().url());if(u.pathname==='/gate.js'||u.pathname==='/guard.js')return r.fulfill({body:'',contentType:'text/javascript'});
    const fp=path.join(root,u.pathname.endsWith('/')?u.pathname+'index.html':u.pathname);return fs.existsSync(fp)?r.fulfill({path:fp}):r.fulfill({status:404,body:''})});
  await p.clock.install({time:new Date('2026-12-16T10:42:00')});
  await p.goto('http://tools.test/'+PAGE+'/?sample');
  const {L,I}=mk();
  await p.evaluate(([L,I])=>GIDCBoard.draw({revision:5,changed_at:'2026-12-16T15:41:00Z',last_seen:new Date().toISOString(),trucks:['GMC 1','GMC 2','Ford','Muffin'],window_from:'2026-11-16',window_to:'2027-02-14'},L,I),[L,I]);
  await p.clock.runFor(1500);
  console.log(await p.evaluate(()=>[document.querySelectorAll('.r.same').length,[...document.querySelectorAll('.sd')].map(x=>x.textContent).join(',')]));
  await p.screenshot({path:OUT});await b.close();
})();
