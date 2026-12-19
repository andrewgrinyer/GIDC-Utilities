// Quotation Utility 2.99.21 (Andrew 19 Dec 2026): a change order from Final
// Measure is reviewed on the job. Approve, No Price Change issues the next
// Change Order on the customer's signature from the house; Approve and Send
// to Sign updates and reprices the quote and sends it to sign; Decline needs a
// reason and changes nothing. A rep sees it and cannot decide.
//
//   node tests/change-order-review.js      (SHOTS=dir saves pictures)
//
// Serves measurement-app/ with the Supabase address pointed at this test
// server, which stands in for the jobs table, the change order functions,
// send-contract and remote-sign (never the real Supabase).
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http'), os = require('os');
const DIR = path.join(__dirname, '..', 'measurement-app');
const TYPES = {'.js':'text/javascript', '.png':'image/png', '.jpg':'image/jpeg', '.pdf':'application/pdf'};
let fails = 0;
const check = (name, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok ? '' : '  got: ' + String(JSON.stringify(got)).slice(0, 500))); if(!ok) fails++; };
const pdftext = file => { try{ return require('child_process').execFileSync('pdftotext', [file, '-']).toString(); }catch(e){ return null; } };
const SIG = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';
const db = {jobs:{}, cos:[], may:true, calls:[], pdf:null};
let origin = '';
const body = q => new Promise(ok => { let b = ''; q.on('data', c => b += c); q.on('end', () => ok(b)); });
const server = http.createServer(async (q, r) => {
  const u = decodeURIComponent(q.url.split('?')[0]);
  const send = (code, obj) => { r.writeHead(code, {'Content-Type':'application/json'}); r.end(JSON.stringify(obj)); };
  if(u === '/rest/v1/jobs' && q.method === 'POST'){ const row = JSON.parse(await body(q)); db.jobs[row.id] = row; return send(201, []); }
  if(u === '/rest/v1/jobs'){ const m = /id=eq\.([^&]+)/.exec(q.url);
    return send(200, m ? [db.jobs[decodeURIComponent(m[1])]].filter(Boolean) : Object.values(db.jobs).map(j => ({...j, data:undefined}))); }
  if(u === '/rest/v1/rpc/gidc_co_list'){ const b = JSON.parse(await body(q));
    return send(200, {may_decide: db.may, items: db.cos.filter(c => b.p_id ? c.id === b.p_id : c.job_id === b.p_job)}); }
  if(u === '/rest/v1/rpc/gidc_co_decide'){ const b = JSON.parse(await body(q)); db.calls.push(['decide', b]);
    const c = db.cos.find(x => x.id === b.p_id);
    if(c.status !== 'waiting') return send(400, {message:'This change order was already decided'});
    Object.assign(c, {status:b.p_decision, reason:b.p_reason, decided_by_name:'Ashley Office', decided_at:'2026-12-19T19:30:00Z',
      price_was:b.p_price_was, price_now:b.p_price_now, contract_rev:b.p_rev}); return send(200, c); }
  if(u === '/functions/v1/send-change-order'){ db.calls.push(['mail', JSON.parse(await body(q))]); return send(200, {sent:true}); }
  if(u === '/functions/v1/send-contract'){ const b = JSON.parse(await body(q)); db.calls.push(['contract', {id:b.id, filename:b.filename}]);
    db.pdf = Buffer.from(b.pdf, 'base64'); return send(200, {to:['jane@example.com', 'ashley@grinyer.ca'], stored:'contracts/x.pdf'}); }
  if(u === '/functions/v1/remote-sign'){ const b = JSON.parse(await body(q)); db.calls.push(['remote', b.action]);
    if(b.action === 'send') return send(200, {ok:true, request:{id:'req-1', status:'sent', sentAt:'2026-12-19T19:40:00.000Z', sentTo:'jane@example.com'}});
    return send(200, {ok:true}); }
  if(u.startsWith('/rest/') || u.startsWith('/auth/') || u.startsWith('/functions/') || u.startsWith('/storage/')) return send(200, []);
  let p = u === '/' ? '/index.html' : u;
  const f = path.join(DIR, p);
  if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  let out = fs.readFileSync(f);
  if(p === '/index.html') out = out.toString('utf8').replace("supabaseUrl: 'https://baakegbtuygtldksmant.supabase.co'", "supabaseUrl: '" + origin + "'");
  r.setHeader('Content-Type', TYPES[path.extname(p)] || 'text/html'); r.end(out);
});
const co = (id, changes, extra) => Object.assign({id, order_id:'o1', job_id:'', status:'waiting', changes, customer:'Jane Sample', rep_name:'Sam Rep',
  sent_by_name:'Kevin Tech', created_at:'2026-12-19T19:00:00Z', sign_off:{name:'Jane Sample', at:'2026-12-19T18:55:00Z', sig:SIG}}, extra || {});

(async () => {
  await new Promise(ok => server.listen(0, ok));
  origin = 'http://127.0.0.1:' + server.address().port;
  const browser = await chromium.launch();
  const errors = [];
  const pg = await browser.newPage({viewport:{width:1280, height:900}});
  pg.on('pageerror', e => errors.push(e.message));
  await pg.goto(origin + '/');
  // a signed job: Foyer single swing, Closet bifold, both STD White
  const jobId = await pg.evaluate(async () => {
    state.me = {name:'Ashley Office', role:'user'};
    const j = newJob(); delete j.sizing; Object.assign(j, {customer:'Jane Sample', address:'12 Main St', city:'Cambridge', phone:'519 555 1234',
      email:'jane@example.com', salesRep:'Sam Rep', leadTime:'8-10 Weeks', docType:'Sales Contract - Cash Web Pricing'}); j.openings = [];
    [['Foyer', 'Single Swing', 'Columbia', 'Passage', 'R -Latitude Standard', 'Matte Black'],
     ['Closet', 'Bifold', 'Kingston', 'Bifold Knob', 'N/A', 'Matte Black']].forEach(([loc, type, style, ht, hs, col]) => {
      const op = newOpening(j.openings.length + 1); delete op.openW; delete op.openH; op.location = loc; op.existingType = type; op.width = type === 'Bifold' ? '30' : '32'; op.height = 80;
      Object.assign(op.options[0].v, {doorType:type, productType:'1.375 Hollow', doorStyle:style, jamb:'', routerStop:'NO', reStile:'NO',
        install:'YES', paintColour:'STD White', handleType:ht, handleStyle:hs, hwColour:col}); applyQtyRule(op); j.openings.push(op); });
    state.job = j; render(); await getCalc(); calcJob(j);
    j.signed = {v:1, at:'2026-12-10T15:00:00.000Z', name:'Jane Sample', by:'Sam Rep', where:'in person', fp:signFp(j), marks:{}, rev:0, opt:'A', qrev:1};
    markSigned(j); await persist(); return j.id;
  });
  db.cos.push(co('c0000000-0000-0000-0000-000000000001', [
    {opening:'1', location:'Foyer', kind:'colour', was:'STD White', now:'Chantilly Lace', set:{paintColour:'Chantilly Lace'}},
    {opening:'2', location:'Closet', kind:'hardware', was:'Bifold Knob, N/A, Matte Black', now:'Bifold Knob, N/A, Satin Nickel',
     set:{handleType:'Bifold Knob', handleStyle:'N/A', hwColour:'Satin Nickel'}}], {job_id: jobId}));

  // 1. the email link opens the job with the review open, prices worked out
  await pg.evaluate(() => { state.view = 'jobs'; state.job = null; location.hash = '#co=c0000000-0000-0000-0000-000000000001'; CO.linkDone = false; render(); });
  await pg.waitForSelector('.co-card .co-price');
  await pg.waitForFunction(() => CO.price && !CO.price.busy, null, {timeout:30000});
  const p1 = await pg.evaluate(() => CO.price);
  let txt = await pg.locator('.co-card').innerText();
  check('the link opens the job with the request on top', /Change Order Request from Final Measure, waiting for review/.test(txt) && /Chantilly Lace/.test(txt) && /Satin Nickel/.test(txt), txt.slice(0, 300));
  check('the review shows the quote now and with the changes', typeof p1.was === 'number' && typeof p1.now === 'number', p1);
  check('signature from the house is shown', await pg.locator('.co-sig img').count() === 1 && /Signed for by Jane Sample at the house/.test(txt));
  check('nothing on the job changed by looking', await pg.evaluate(() => state.job.openings[0].options[0].v.paintColour === 'STD White' && signedOk(state.job)));
  if(process.env.SHOTS) await pg.locator('.co-card').screenshot({path: path.join(process.env.SHOTS, 'qu-co-review.png')});
  const same = Math.abs(p1.was - p1.now) < 0.005;
  check('same price: Approve, No Price Change is offered', same && !(await pg.$eval('[data-co="same"]', b => b.disabled)), p1);

  // 2. approve with no price change
  await pg.click('[data-co="same"]'); await pg.waitForSelector('#sure [data-sure="yes"]');
  check('asks first, naming Change Order 001', /Change Order 001/.test(await pg.locator('#sure').innerText()));
  await pg.click('#sure [data-sure="yes"]');
  for(let i = 0; i < 60 && !db.calls.some(c => c[0] === 'mail'); i++) await pg.waitForTimeout(250);
  const s = await pg.evaluate(() => ({signed: state.job.signed, ok: signedOk(state.job), contracts: state.job.contracts,
    v1: state.job.openings[0].options[0].v.paintColour, v2: state.job.openings[1].options[0].v.hwColour, n: state.job.openings.map(o => o.number)}));
  check('the doors took the new colour and hardware, door numbers unchanged', s.v1 === 'Chantilly Lace' && s.v2 === 'Satin Nickel' && s.n.join() === '1,2', s);
  check('Change Order 001, signed on the house signature, the old contract superseded', s.ok && s.signed.rev === 1 && s.signed.where === 'change order' &&
    s.signed.changeOrder.name === 'Jane Sample' && s.contracts.length === 1 && s.contracts[0].supersededBy === 1, {rev: s.signed.rev, where: s.signed.where, contracts: s.contracts});
  const dec = db.calls.find(c => c[0] === 'decide');
  check('the decision is recorded as approved with both prices and the revision', dec && dec[1].p_decision === 'approved' && dec[1].p_rev === 1 && dec[1].p_price_was === p1.was, dec);
  check('the contract went to the customer, then the decision email', db.calls.some(c => c[0] === 'contract') && db.calls.some(c => c[0] === 'mail' && c[1].kind === 'decision'), db.calls.map(c => c[0]));
  const saved = db.jobs[jobId] && db.jobs[jobId].data;
  check('the job was saved with the change order', saved && saved.signed.rev === 1 && saved.openings[0].options[0].v.paintColour === 'Chantilly Lace', saved && saved.signed);
  if(db.pdf){ const f = path.join(os.tmpdir(), 'co-review.pdf'); fs.writeFileSync(f, db.pdf); if(process.env.SHOTS) fs.copyFileSync(f, path.join(process.env.SHOTS, 'qu-co-change-order-001.pdf'));
    const t = pdftext(f);
    if(t === null) console.log('SKIP PDF text (no pdftotext)');
    else check('the PDF says Change Order 001 at the Final Measure, the changes and who approved', /Change Order 001 at the Final Measure/.test(t) && /Chantilly Lace/.test(t) &&
      /Ashley Office/.test(t) && /Jane Sample/.test(t), t.slice(-900)); }
  txt = await pg.locator('#app').innerText();
  check('the job shows the decision as a line, no request waiting', /Change order from Final Measure: Approved, no price change by Ashley Office/.test(txt) && !(await pg.locator('.co-card').count()));

  // 3. a change that moves the price: Send to Sign
  db.cos.push(co('c0000000-0000-0000-0000-000000000002', [
    {opening:'1', location:'Foyer', kind:'hardware', was:'Passage, R -Latitude Standard, Matte Black', now:'Customer Supplied, R -Latitude Standard, Matte Black',
     set:{handleType:'Customer Supplied', handleStyle:'R -Latitude Standard', hwColour:'Matte Black'}}], {job_id: jobId}));
  db.calls = [];
  await pg.evaluate(() => coLoad(state.job, true)); await pg.click('[data-co="open"]');
  await pg.waitForFunction(() => CO.price && !CO.price.busy, null, {timeout:30000});
  const p2 = await pg.evaluate(() => CO.price);
  console.log('     price with Customer Supplied: was ' + p2.was + ', now ' + p2.now);
  if(Math.abs(p2.was - p2.now) >= 0.005) check('price moves: Approve, No Price Change is off', await pg.$eval('[data-co="same"]', b => b.disabled));
  await pg.click('[data-co="sign"]'); await pg.waitForSelector('#sure [data-sure="yes"]');
  await pg.click('#sure [data-sure="yes"]');
  for(let i = 0; i < 60 && !db.calls.some(c => c[0] === 'mail'); i++) await pg.waitForTimeout(250);
  const d2 = db.calls.find(c => c[0] === 'decide');
  check('Send to Sign: the link goes to the customer, then the decision is recorded', db.calls.some(c => c[0] === 'remote') && d2 && d2[1].p_decision === 'sent_to_sign' && d2[1].p_rev === 2,
    db.calls);
  check('the quote now has the new hardware and is not signed until the customer signs', await pg.evaluate(() =>
    state.job.openings[0].options[0].v.handleType === 'Customer Supplied' && !signedOk(state.job) && state.job.signed.rev === 1));

  // 4. decline needs a reason, changes nothing
  db.cos.push(co('c0000000-0000-0000-0000-000000000003', [
    {opening:'2', location:'Closet', kind:'colour', was:'STD White', now:'Alabaster', set:{paintColour:'Alabaster'}}], {job_id: jobId}));
  db.calls = [];
  await pg.evaluate(() => coLoad(state.job, true)); await pg.click('[data-co="open"]');
  await pg.waitForFunction(() => CO.price && !CO.price.busy, null, {timeout:30000});
  await pg.click('[data-co="decline"]'); await pg.waitForTimeout(300);
  check('decline with no reason is refused', !db.calls.some(c => c[0] === 'decide') && !(await pg.locator('#sure [data-sure="yes"]').isVisible().catch(() => false)));
  await pg.fill('#co-reason', 'Alabaster is not in stock'); await pg.click('[data-co="decline"]');
  await pg.waitForSelector('#sure [data-sure="yes"]'); await pg.click('#sure [data-sure="yes"]');
  for(let i = 0; i < 40 && !db.calls.some(c => c[0] === 'mail'); i++) await pg.waitForTimeout(250);
  const d3 = db.calls.find(c => c[0] === 'decide');
  check('declined with the reason; the closet stays STD White', d3 && d3[1].p_decision === 'declined' && d3[1].p_reason === 'Alabaster is not in stock' &&
    await pg.evaluate(() => state.job.openings[1].options[0].v.paintColour === 'STD White'), d3);

  // 5. a rep sees a waiting request and cannot decide
  db.cos.push(co('c0000000-0000-0000-0000-000000000004', [
    {opening:'2', location:'Closet', kind:'colour', was:'STD White', now:'Pure White', set:{paintColour:'Pure White'}}], {job_id: jobId}));
  db.may = false;
  await pg.evaluate(() => { state.me = {name:'Sam Rep', role:'sales'}; return coLoad(state.job, true); }); await pg.click('[data-co="open"]');
  await pg.waitForFunction(() => CO.price && !CO.price.busy, null, {timeout:30000});
  check('the rep sees it with no buttons, told who decides', await pg.locator('[data-co="same"],[data-co="sign"],[data-co="decline"]').count() === 0 &&
    /An administrator or the change order group decides this one/.test(await pg.locator('.co-card').innerText()));
  if(process.env.SHOTS) await pg.screenshot({path: path.join(process.env.SHOTS, 'qu-co-job.png')});
  check('no page errors', errors.length === 0, errors);
  await browser.close(); server.close(); process.exit(fails ? 1 : 0);
})();
