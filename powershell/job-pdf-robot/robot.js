/* GIDC Job PDF Robot (Andrew 25 Dec 2026: "Let's make a program to just go and
   save these. This needs to be a fully automated process. No buttons no
   salesperson employee person").

   Runs on SVR-GDDC from GIDC live, all the time. Every few minutes it:
     1. asks the job-files edge function for every Quotation Utility job and a
        fingerprint of its data; a job it has not seen, or whose data changed,
        is opened in the real Quotation Utility page (measurement.gidc.ca, in a
        hidden browser, signed out) and every PDF the job should have and does
        not have yet is made there: Initial Measurement, each estimate
        revision, the signed closet design;
     2. asks for every confirmed final measure without its report and makes
        the Final Measurement Report in the real Final Measure page;
     3. sends each PDF back to the edge function, which stores and records it.
   The job files program (gidc-job-files.ps1) then puts them in the folders.
   The pages are never signed in: every call to Supabase from them is blocked,
   the data comes from this program. Nothing is written to any job.

   node robot.js [--once] [--dry]      key: env GIDC_KPI_KEY (machine) */
'use strict';
const fs = require('fs'), path = require('path');
process.env.PLAYWRIGHT_BROWSERS_PATH = process.env.PLAYWRIGHT_BROWSERS_PATH || path.join(__dirname, 'browsers');   // the install puts Chromium here
if(!process.env.GIDC_KPI_KEY && process.platform === 'win32'){         // set for the machine, maybe after GIDC live started
  try{ process.env.GIDC_KPI_KEY = require('child_process').execFileSync('powershell.exe', ['-NoProfile', '-Command',
    "[Environment]::GetEnvironmentVariable('GIDC_KPI_KEY','Machine')"], {encoding:'utf8'}).trim(); }catch(e){}
}
const { chromium } = (() => { try{ return require('playwright-core'); }catch(e){ return require('playwright'); } })();
const URL = process.env.GIDC_JPR_API || 'https://baakegbtuygtldksmant.supabase.co/functions/v1/job-files';
const ANON = 'sb_publishable_CSwwslH9Jt60-WK2fEJORw_k-R9n8Vj';
const QU = process.env.GIDC_JPR_QU || 'https://measurement.gidc.ca/', FM = process.env.GIDC_JPR_FM || 'https://finalmeasure.gidc.ca/';   // test: local copies
const KEY = process.env.GIDC_KPI_KEY || '';
const ONCE = process.argv.includes('--once'), DRY = process.argv.includes('--dry');
const EVERY = 180 * 1000, FRESH = 60 * 60 * 1000;          // look every 3 minutes, reload the apps hourly
const STATE = process.env.GIDC_JPR_STATE || 'C:\\GIDC\\state\\job-pdf-robot.json';
const LOG = process.env.GIDC_JPR_LOG || 'C:\\GIDC\\logs\\job-pdf-robot-detail.log';
const OLD = Date.parse('2026-12-04T00:00:00Z');            // jobs before the original measurement lock (QU 2.85, 3 Dec)

function log(m){ const t = new Date().toISOString() + ' ' + m; console.log(t); try{ fs.mkdirSync(path.dirname(LOG), {recursive:true}); fs.appendFileSync(LOG, t + '\r\n'); }catch(e){} }
function loadState(){ try{ return JSON.parse(fs.readFileSync(STATE, 'utf8')); }catch(e){ return {seen:{}}; } }
function saveState(s){ if(DRY) return; try{ fs.mkdirSync(path.dirname(STATE), {recursive:true}); fs.writeFileSync(STATE + '.part', JSON.stringify(s)); fs.renameSync(STATE + '.part', STATE); }catch(e){ log('state not saved: ' + e.message); } }
async function api(body){
  const r = await fetch(URL, {method:'POST', headers:{apikey:ANON, Authorization:'Bearer ' + ANON, 'x-gidc-key':KEY, 'Content-Type':'application/json'}, body:JSON.stringify(body)});
  const j = await r.json().catch(() => ({}));
  if(!r.ok || j.error) throw new Error(body.action + ': ' + (j.error || r.status));
  return j;
}

let browser = null, pages = {};
async function page(which){
  const p0 = pages[which];
  if(p0 && Date.now() - p0.at < FRESH && !p0.p.isClosed()) return p0.p;
  if(p0) await p0.ctx.close().catch(() => {});
  if(!browser) browser = await chromium.launch({headless:true});
  const ctx = await browser.newContext({serviceWorkers:'block', viewport:{width:1280, height:900}});
  await ctx.route(/supabase\.co/, r => r.abort());          // signed out: the data comes from this program only
  const p = await ctx.newPage();
  p.on('pageerror', e => log(which + ' page: ' + String(e).slice(0, 200)));
  await p.goto(which === 'qu' ? QU : FM, {waitUntil:'load', timeout:60000});
  await p.waitForTimeout(1500);
  const ver = await p.evaluate(() => (typeof VERSION !== 'undefined' ? VERSION : ((document.body.innerText.match(/GIDC Quotation Utility [\d.]+/) || [document.title])[0]))).catch(() => '?');
  log('opened ' + (which === 'qu' ? 'Quotation Utility' : 'Final Measure') + ' ' + ver);
  pages[which] = {p, ctx, at:Date.now()};
  return p;
}

// one job in the Quotation Utility page: every PDF it should have that is not on file
async function makeJob(id){
  const got = await api({action:'robot-job', id});
  const job = got.job || {};
  let design = null;
  if(got.design_url && job.closetFile && job.signed){
    const r = await fetch(got.design_url);
    if(r.ok) design = Buffer.from(await r.arrayBuffer()).toString('base64');
  }
  const c = new Date(job.created || 0).getTime();
  const backfill = !job.orig && !(c >= OLD);                  // old jobs get their Initial Measurement from the job as it is
  const p = await page('qu');
  const out = await p.evaluate(async ({job, keys, design, backfill}) => {
    if(design && job.closetFile && job.closetFile.path) DESIGNS[job.closetFile.path] = Uint8Array.from(atob(design), ch => ch.charCodeAt(0));
    const wants = jfWants(job, backfill).filter(w => !keys.includes(w.key));
    const res = [];
    for(const w of wants){
      const copy = JSON.parse(JSON.stringify(job));
      try{
        let b; for(let i = 0; i < 3; i++){ try{ b = await w.make(copy); break; }catch(e){ if(e && e.message === 'busy' && i < 2) continue; throw e; } }
        let s = ''; for(let i = 0; i < b.length; i += 32768) s += String.fromCharCode.apply(null, b.subarray(i, i + 32768));
        res.push({key:w.key, kind:w.kind, grp:w.grp, folder:w.folder, title:w.title, at:w.at, pdf:btoa(s)});
      }catch(e){ res.push({key:w.key, error:String(e && e.message || e)}); }
    }
    return res;
  }, {job, keys:got.keys || [], design, backfill});
  return out;
}
async function makeFinal(o){
  const p = await page('fm');
  return p.evaluate(async o => {
    const b = await finalPdf(o);
    let s = ''; for(let i = 0; i < b.length; i += 32768) s += String.fromCharCode.apply(null, b.subarray(i, i + 32768));
    return btoa(s);
  }, o);
}
async function send(job, f){
  if(DRY){ log('TRY: would save ' + job + ' ' + f.key + ' (' + f.title + ', ' + Math.round(f.pdf.length * 0.75 / 1024) + ' KB)'); return; }
  const r = await api({action:'robot-add', job, key:f.key, kind:f.kind, grp:f.grp, folder:f.folder, title:f.title, doc_at:f.at || null, pdf:f.pdf});
  log((r.new ? 'saved ' : 'already on file ') + job + ' ' + f.key + ' (' + f.title + ')');
}

async function round(st){
  let made = 0, bad = 0;
  const list = (await api({action:'robot-jobs'})).jobs || [];
  const todo = list.filter(j => st.seen[j.id] !== j.h);
  if(todo.length) log(todo.length + ' of ' + list.length + ' jobs to look at');
  for(const j of todo){
    try{
      const res = await makeJob(j.id);
      let ok = true;
      for(const f of res){
        if(f.error){ ok = false; bad++; log('not made ' + j.id + ' ' + f.key + ': ' + f.error); continue; }
        await send(j.id, f); made++;
      }
      if(ok) st.seen[j.id] = j.h;
    }catch(e){ bad++; log('job ' + j.id + ': ' + e.message); }
    if(made && made % 10 === 0) saveState(st);
  }
  const finals = (await api({action:'robot-finals'})).orders || [];
  for(const o of finals){
    const job = o.form.fromJob.id, at = o.form.finalMeasure.confirmedAt;
    try{ await send(job, {key:'final:' + at, kind:'final', grp:'final', folder:'order', title:'Final Measurement Report', at, pdf:await makeFinal(o)}); made++; }
    catch(e){ bad++; log('final report ' + (o.order_ref || o.id) + ': ' + e.message); }
  }
  saveState(st);
  if(made || bad) log('round done: ' + made + ' PDFs, ' + bad + ' problems');
}

(async () => {
  if(!KEY){ log('No GIDC_KPI_KEY on this machine'); process.exit(2); }
  log('Job PDF robot started' + (DRY ? ' (TRY, nothing saved)' : ''));
  const st = loadState();
  for(;;){
    try{ await round(st); }catch(e){ log('round failed: ' + e.message); for(const k of Object.keys(pages)){ await pages[k].ctx.close().catch(() => {}); delete pages[k]; } }
    if(ONCE) break;
    await new Promise(ok => setTimeout(ok, EVERY));
  }
  if(browser) await browser.close().catch(() => {});
})();
