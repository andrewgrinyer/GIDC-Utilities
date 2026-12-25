// The job PDF robot against local copies of both apps and a stand in for the
// job-files edge function. Needs /tmp/samp/job-files-sample-job.json from
// node tests/job-files-pdfs.js /tmp/samp.   node tests/job-pdf-robot.js
const http = require('http'), fs = require('fs'), path = require('path'), { spawnSync, spawn } = require('child_process');
const root = path.join(__dirname, '..');
const stat = dir => http.createServer((q, s) => { let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(root, dir, p); if(!fs.existsSync(f)){ s.writeHead(404); return s.end(); }
  s.writeHead(200, {'Content-Type': f.endsWith('.js') ? 'text/javascript' : f.endsWith('.png') ? 'image/png' : 'text/html'}); s.end(fs.readFileSync(f)); });
const job = JSON.parse(fs.readFileSync('/tmp/samp/job-files-sample-job.json', 'utf8'));
const order = {id:'o1', order_ref:'Sample 5310', customer_addr:'12 Main St', customer_city:'Cambridge',
  form:{fromJob:{id:'j1', rep:'Andrew'}, finalMeasure:{confirmedAt:'2026-12-24T15:30:00.000Z', confirmedBy:'Kevin'},
  rows:[{id:'r1', opening:'1', doorType:'Bifold', sold:{openW:'48'}, final:{wT:'48.25', wM:'48.125', wB:'48.25', hL:'80.5', hM:'80.5', hR:'80.625', openW:'48.25', openH:'80.5'}}]}};
const adds = []; let finalsAsked = 0;
const api = http.createServer((q, s) => { let b = ''; q.on('data', c => b += c); q.on('end', () => {
  const j = JSON.parse(b || '{}'); const out = x => { s.writeHead(200, {'Content-Type':'application/json'}); s.end(JSON.stringify(x)); };
  if(q.headers['x-gidc-key'] !== 'test') { s.writeHead(401); return s.end('{"error":"no"}'); }
  if(j.action === 'robot-jobs') return out({ok:true, jobs:[{id:'j1', h:'a'}]});
  if(j.action === 'robot-job') return out({ok:true, job, keys:[], design_url:''});
  if(j.action === 'robot-finals') return out({ok:true, orders: finalsAsked++ ? [] : [order]});
  if(j.action === 'robot-add'){ adds.push({key:j.key, title:j.title, folder:j.folder, pdf:Buffer.from(j.pdf, 'base64').slice(0, 4).toString()}); return out({ok:true, new:true}); }
  out({error:'?'}); }); });
const qu = stat('measurement-app'), fm = stat('final-measure');
Promise.all([qu, fm, api].map(x => new Promise(ok => x.listen(0, ok)))).then(() => {
  const env = Object.assign({}, process.env, {GIDC_KPI_KEY:'test', GIDC_JPR_API:'http://127.0.0.1:' + api.address().port + '/',
    GIDC_JPR_QU:'http://127.0.0.1:' + qu.address().port + '/', GIDC_JPR_FM:'http://127.0.0.1:' + fm.address().port + '/',
    GIDC_JPR_STATE:'/tmp/jpr-state.json', GIDC_JPR_LOG:'/tmp/jpr.log'});
  try{ fs.unlinkSync('/tmp/jpr-state.json'); }catch(e){}
  const run = () => new Promise(ok => { const c = spawn('node', [path.join(root, 'powershell/job-pdf-robot/robot.js'), '--once'], {env, stdio:'inherit'}); c.on('exit', ok); });
  (async () => {
    await run();
    const n1 = adds.length; await run();                       // second round: the job is unchanged, nothing again
    console.log(adds.map(a => a.key + ' | ' + a.title + ' | ' + a.folder + ' | ' + a.pdf).join('\n'));
    const ok = adds.some(a => a.key === 'initial') && adds.some(a => a.key === 'estimate:A:1') && adds.some(a => a.key === 'final:2026-12-24T15:30:00.000Z')
      && adds.every(a => a.pdf === '%PDF') && adds.length === n1;
    console.log(ok ? 'PASS' : 'FAIL'); process.exitCode = ok ? 0 : 1;
    [qu, fm, api].forEach(x => x.close());
  })();
});
