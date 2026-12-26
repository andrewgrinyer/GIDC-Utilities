// Schedule Viewer edit mode (Tools 3.139) on made up data: an admin turns on
// Edit Schedule; a Paint dropped before its Prime is refused; a Cut dragged a
// day later takes Prime, Paint and Package along (Friday closed, skipped); a
// finished step will not drag; a move onto or past a booked install gets the
// big red warning (Put It Back, or a second press to move anyway); Undo.
// Database calls are answered by a stand in (no Supabase).
//   node docs/schedule-edit-test.js /tmp/se
const {chromium}=require('playwright');const fs=require('fs');const path=require('path');
const root=path.join(__dirname,'..','tools-site');
const OUT=process.argv[2]||'/tmp/se';fs.mkdirSync(OUT,{recursive:true});
function mk(){
  const names=['Patel','Henderson','MacLeod','Nguyen','Kowalski','Bernard','Singh','Fischer','Tremblay','Lopez','Wright','Campbell','Rossi','Murray','Chen','Dubois'];
  const cols=[['Extra White','SW 7006'],['Pure White','SW 7005'],['Alabaster','SW 7008']];
  const days=['2026-12-14','2026-12-15','2026-12-16','2026-12-17','2026-12-21','2026-12-22','2026-12-23','2026-12-24'];
  const L=[];let no=5100,ni=0;
  const add=(day,step,o)=>L.push({line_key:step+'|'+o.no,day,step,colour:o.c[0],colour_code:o.c[1],order_no:String(o.no),client:o.name,access_order_id:o.no+2,panels:o.p,doors:o.d,doors_done:o.done&&o.done[step]?o.d:0,order_status:'In Production',install_date:o.inst||null,order_doors:o.d,doors_ready:0,pulled_at:'2026-12-16T15:00:00Z'});
  const mkO=()=>({no:no++,name:names[ni++%names.length],c:cols[ni%cols.length],p:4+ni%9,d:2+ni%6});
  for(let k=0;k<10;k++){const o=mkO();const s=k%5;['cut','prime','paint','package'].forEach((st,j)=>{if(days[s+j])add(days[s+j],st,o);});}
  let o=mkO();o.name='Kowalski Test';o.inst='2026-12-22';add('2026-12-15','cut',o);add('2026-12-16','prime',o);add('2026-12-17','paint',o);add('2026-12-17','package',o);
  o=mkO();o.name='Finished Cut';o.done={cut:1};add('2026-12-14','cut',o);add('2026-12-16','prime',o);
  return L;
}
(async()=>{
  const b=await chromium.launch();const p=await b.newPage({viewport:{width:+(process.env.W||1600),height:+(process.env.H||1500)},deviceScaleFactor:+(process.env.DPR||1)});
  const errs=[];p.on('pageerror',e=>errs.push(e.message));
  await p.route('**/*',r=>{const u=new URL(r.request().url());if(u.pathname==='/gate.js'||u.pathname==='/guard.js')return r.fulfill({body:'',contentType:'text/javascript'});
    const fp=path.join(root,u.pathname.endsWith('/')?u.pathname+'index.html':u.pathname);return fs.existsSync(fp)?r.fulfill({path:fp}):r.fulfill({status:404,body:''})});
  await p.clock.install({time:new Date('2026-12-16T10:42:00')});
  await p.goto('http://tools.test/schedule/?sample');
  await p.evaluate(()=>{ window.__calls=[]; window.__moves=[];
    GIDCBoard.admin(function(name, body){ __calls.push([name, body]);
      if(name==='sched_moves_recent') return Promise.resolve(JSON.parse(JSON.stringify(__moves)));
      if(name==='sched_move'){ if(!body.p_late_ok && body.p_step==='package' && body.p_to>='2026-12-22') return Promise.reject(new Error('INSTALL:'+JSON.stringify({order_no:'5110',client:'Kowalski Test',install:'2026-12-22',truck:'GMC 1',package:body.p_to,latest:body.p_to})));
        const m={id:__moves.length+1,order_no:String(body.p_order-2),dates:GIDCBoard.lastMove().dates,status:'queued',source:'schedule'}; __moves.push(m); return Promise.resolve({ok:true,move:m.id,dates:m.dates}); }
      if(name==='sched_move_cancel'){ __moves.forEach(m=>{ if(m.id===body.p_id) m.status='cancelled'; }); return Promise.resolve({ok:true}); }
      return Promise.reject(new Error('unknown '+name)); }); });
  const L=mk();
  await p.evaluate((L)=>GIDCBoard.draw({revision:5,changed_at:'2026-12-16T15:41:00Z',last_seen:new Date().toISOString(),trucks:['GMC 1','GMC 2','Ford','Muffin'],window_from:'2026-11-16',window_to:'2027-02-14'},L,[]),L);
  await p.clock.runFor(800);
  await p.screenshot({path:OUT+'/0-view-with-edit-button.png'});
  console.log('edit button shown:', await p.isVisible('#edit'));
  await p.click('#edit'); await p.clock.runFor(800);
  await p.screenshot({path:OUT+'/1-edit-mode.png',fullPage:true});
  const box=async(sel)=>{const e=await p.$(sel);await e.scrollIntoViewIfNeeded();return e.boundingBox();};
  const drag=async(from,to,shot)=>{const a=await box(from),t=await box(to);
    await p.mouse.move(a.x+a.width/2,a.y+a.height/2);await p.mouse.down();
    await p.mouse.move(a.x+a.width/2+20,a.y+a.height/2+5,{steps:3});
    const t2=await (await p.$(to)).boundingBox();
    await p.mouse.move(t2.x+t2.width/2,t2.y+t2.height/2,{steps:8});
    if(shot) await p.screenshot({path:shot});
    await p.mouse.up(); await p.clock.runFor(600);};
  const day=async(step)=>p.getAttribute('.r[data-o="5112"][data-step="'+step+'"]','data-day');
  // refused: Kowalski paint (Thu 17) onto Tue 15, before its prime (Wed 16)
  await drag('.r[data-o="5112"][data-step="paint"]','.blk[data-step="paint"][data-day="2026-12-15"]',OUT+'/2-refused-while-dragging.png');
  console.log('refused: calls', JSON.stringify(await p.evaluate(()=>__calls.filter(c=>c[0]==='sched_move'))), '| toast:', await p.textContent('#toast'));
  // allowed: Kowalski cut Tue 15 to Wed 16, the rest follow
  await drag('.r[data-o="5112"][data-step="cut"]','.blk[data-step="cut"][data-day="2026-12-16"]',OUT+'/3-cut-drag-takes-the-rest.png');
  await p.clock.runFor(4500);
  console.log('after cut drag: cut', await day('cut'), 'prime', await day('prime'), 'paint', await day('paint'), 'package', await day('package'));
  console.log('rpc:', JSON.stringify(await p.evaluate(()=>__calls.filter(c=>c[0]==='sched_move').slice(-1))));
  await p.screenshot({path:OUT+'/4-moving.png',fullPage:true});
  // finished cut will not drag
  await drag('.r[data-o="5113"][data-step="cut"]','.blk[data-step="cut"][data-day="2026-12-15"]');
  console.log('finished: toast', await p.textContent('#toast'), '| calls', await p.evaluate(()=>__calls.filter(c=>c[0]==='sched_move').length));
  // package past the install (Tue 22) asks
  await drag('.r[data-o="5112"][data-step="package"]','.blk[data-step="package"][data-day="2026-12-23"]');
  await p.clock.runFor(300);
  console.log('install warning:', (await p.textContent('#iwarn')).replace(/\s+/g,' '));
  await p.screenshot({path:OUT+'/5-install-warning.png'});
  await p.click('#iwarn [data-w="back"]'); await p.clock.runFor(300);
  console.log('after Put It Back package', await day('package'), '| calls', await p.evaluate(()=>__calls.filter(c=>c[0]==='sched_move').length));
  await drag('.r[data-o="5112"][data-step="package"]','.blk[data-step="package"][data-day="2026-12-23"]');
  await p.clock.runFor(300);
  await p.click('#iwarn [data-w="ask"]'); await p.clock.runFor(100);
  await p.screenshot({path:OUT+'/5b-install-warning-second-step.png'});
  await p.click('#iwarn [data-w="yes"]'); await p.clock.runFor(4500);
  console.log('after Move Anyway package', await day('package'));
  console.log('moves bar:', (await p.textContent('#mvs')).replace(/\s+/g,' '));
  await p.click('#mvs [data-undo="2"]'); await p.clock.runFor(4500);
  console.log('after undo package', await day('package'));
  await p.click('#edit'); await p.clock.runFor(800);
  await p.screenshot({path:OUT+'/6-done-editing.png'});
  console.log('errors:', errs.length ? errs : 'none');
  await b.close();
})();
