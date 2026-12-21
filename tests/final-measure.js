// Final Measure 1.1 (finalmeasure.gidc.ca, final-measure/): the tech walks a sold
// order door by door on a phone, a size far from the first measurement is
// flagged, the Confirm screen lists every change, and the order in the portal
// gets the final sizes, hinges and directions without losing anything the
// office typed meanwhile. Photos go to the companycam function named by door.
// Fake Supabase, nothing leaves the machine.
//
//   node tests/final-measure.js      (SHOTS=dir saves pictures)
const { chromium, devices } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'final-measure');
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p);
  if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : p.endsWith('.png') ? 'image/png' : 'text/html'); r.end(fs.readFileSync(f));
}).listen(8741);
const form = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'sold-order-form.json'), 'utf8'));
// a third door: a pre hung (sold on a rough opening), the only kind asked swing and hinges (1.2)
form.rows.push(Object.assign({}, form.rows[1], {id:'mj3-prehung', opening:'5', location:'Den', width:32.25, asRead:{width:32.25, height:80},
  sold:Object.assign({}, form.rows[1].sold, {cond:'Rough Opening', openW:'32.25', openH:'81', swing:'LO'})}));
const ORDER = {id:'m1', dealer_id:'G1', order_ref:'Mary Smith', customer_name:'GRINYER', status:'draft', customer_addr:'12 Elm St',
  customer_city:'Barrie', door_count:3, created_at:'2026-12-09T20:00:00Z', created_by_name:'Measurement app', form};
let fails = 0; const patches = [], photos = [], jobTouched = [];
const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 700))); if(!ok) fails++; };
(async () => {
  const b = await chromium.launch();
  const ctx = await b.newContext(Object.assign({}, devices['iPhone 13'], {geolocation:{latitude:44.39, longitude:-79.69}, permissions:['geolocation'], acceptDownloads:true}));
  const page = await ctx.newPage();
  const errs = []; page.on('pageerror', e => errs.push(e.message));
  await page.route('https://baakegbtuygtldksmant.supabase.co/**', async route => {
    const req = route.request(), u = new URL(req.url()), m = req.method();
    const j = (x, s=200) => route.fulfill({status:s, contentType:'application/json', body:JSON.stringify(x)});
    if(u.pathname === '/rest/v1/profiles') return j([{name:'Kevin Tech', role:null, measure_tech:true}]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_orders') return j([JSON.parse(JSON.stringify(ORDER))]);
    if(u.pathname === '/rest/v1/rpc/gidc_fm_order') return j(JSON.parse(JSON.stringify(ORDER)));
    if(u.pathname === '/rest/v1/rpc/gidc_fm_save'){   // what sql/final-measure.sql does: merge in, four fields only
      const b = JSON.parse(req.postData()); const ok = ['width', 'height', 'hQty', 'hSize', 'paintColour'];
      ORDER.form.rows = ORDER.form.rows.map(r => { const x = b.p_rows[r.id]; if(!x) return r;
        const set = {}; Object.keys(x.set || {}).filter(k => ok.includes(k)).forEach(k => set[k] = x.set[k]);
        return Object.assign({}, r, {final: x.final}, set); });
      if(b.p_fm) ORDER.form.finalMeasure = b.p_fm;
      patches.push(JSON.parse(JSON.stringify({form: ORDER.form}))); return j({saved:true, status:'draft'}); }
    if(u.pathname.startsWith('/rest/v1/jobs')) { jobTouched.push(m + ' ' + u.pathname); return j([]); }
    if(u.pathname === '/functions/v1/companycam'){ const body = JSON.parse(req.postData());
      if(body.action === 'photo') photos.push({label:body.label, note:body.note, kind:body.kind, job:body.job, lat:body.lat, img:(body.image || '').length});
      return j({project:'p9', url:'https://app.companycam.com/projects/p9'}); }
    return j([]);
  });
  await page.goto('http://localhost:8741/');
  await page.evaluate(() => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id:'u1'}})));
  await page.goto('http://localhost:8741/');
  await page.waitForSelector('[data-open="m1"]');
  const shot = async n => { if(process.env.SHOTS) await page.screenshot({path:path.join(process.env.SHOTS, n), fullPage:true}); };
  await shot('fm-1-list.png');
  check('list shows the sold job, not started', /Mary Smith/.test(await page.innerText('#app')) && /Not started/.test(await page.innerText('#app')), await page.innerText('#app'));
  // the office changes the order while the tech works: a note typed on door 3
  ORDER.form = JSON.parse(JSON.stringify(ORDER.form)); ORDER.form.rows[1].pinStop = 'office typed this';
  // 1.13: logo, a way out, and the search
  check('Grinyer logo in the header, Sign Out on the list', await page.$eval('header .brand img', i => i.naturalWidth > 50) && /Sign Out/.test(await page.innerText('#hdbtn')), null);
  await page.fill('#q', 'nobody here'); 
  check('search with no match shows none', !(await page.$('[data-open="m1"]')) && /0 of/.test(await page.innerText('#app')), await page.innerText('#app'));
  await page.click('[data-fclear]'); await page.fill('#q', 'smith barrie');
  check('every word must match (smith barrie)', !!(await page.$('[data-open="m1"]')), null);
  await page.selectOption('[data-fst]', 'done');
  check('Confirmed filter hides a job not started', !(await page.$('[data-open="m1"]')), null);
  await page.click('[data-fclear]');
  await page.click('[data-open="m1"]'); await page.waitForSelector('#dock');
  check('All Jobs in the header inside a job', /All Jobs/.test(await page.innerText('#hdbtn')), await page.innerText('#hdbtn'));
  await shot('fm-2-job.png');
  // 1.5: the Proliner file, stock ProlinerDoorLibrary, as proven on the Proliner on 10 Dec
  // 1.7: GIDC Options 5.0 is the library unless the phone picked another; pre hung doors stay out
  const [dg] = await Promise.all([page.waitForEvent('download'), page.click('[data-plxml]')]);
  const gx = fs.readFileSync(await dg.path(), 'utf8');
  if(process.env.SHOTS) fs.writeFileSync(path.join(process.env.SHOTS, 'fm-gidc.xml'), gx);
  check('GIDC Options 5.0 file by default: door 3 only (5 is pre hung), Style = location, Existing, WxH, lock backset 2.375',
    /<ProlinerDoor Version="GIDC Options 5.0"/.test(gx) && (gx.match(/<Measurement Name="(\d+)">/g) || []).join() === '<Measurement Name="3">' &&
    /<Style>Bed 1<\/Style>/.test(gx) && /<FloorReference>Existing</.test(gx) && /<BlankDoorWxH_WxH>30x80</.test(gx) &&
    /<Backset>2\.375<\/Backset>\s*<Type>Standard 2\.375 BKST</.test(gx) && /<Type>3 Inch 0\.25 R</.test(gx), gx.slice(0, 2500));
  await page.selectOption('#pl-lib', 'stock');
  const [dl] = await Promise.all([page.waitForEvent('download'), page.click('[data-plxml]')]);
  const plx = fs.readFileSync(await dl.path(), 'utf8');
  check('Proliner file: SMITH 12.xml, the swing door 3 only, Andrew\'s standards, no lock backset',
    dl.suggestedFilename() === 'SMITH 12.xml' && /<Project Name="SMITH 12">/.test(plx) &&
    (plx.match(/<Measurement Name="(\d+)">/g) || []).join() === '<Measurement Name="3">' &&
    /<FloorReveal>0\.5000<\/FloorReveal>/.test(plx) && /<Backset>0\.2500<\/Backset>/.test(plx) && /<FloorReference>Carpet</.test(plx) &&
    !(plx.match(/<Locks>[\s\S]*?<\/Locks>/g) || ['x<Backset>']).some(l => /Backset/.test(l)), {name: dl.suggestedFilename(), head: plx.slice(0, 300)});
  await page.click('#dock .primary');                            // Start at door 1
  // 1.4: sizes go in exactly as in the GIDC Quotation Utility: tap the box, pick the
  // inches then the eighths, or Manual entry on its number pad for an inch not listed
  const size = async (f, v) => {
    await page.click('[data-padof="' + f + '"]'); await page.waitForSelector('#pad');
    const w = Math.floor(v), e = Math.round((v - w) * 8);
    if(await page.$('#pad [data-pk="w' + w + '"]')){ await page.click('#pad [data-pk="w' + w + '"]'); await page.click('#pad [data-pk="pf' + e + '"]'); }
    else { await page.click('#pad [data-pk="manual"]');
      for(const k of String(w)) await page.click('#pad [data-pk="' + k + '"]');
      if(e) await page.click('#pad [data-pk="f' + e + '"]');
      await page.click('#pad [data-pk="done"]'); }
    await page.waitForSelector('#pad', {state:'detached'});
  };
  const red = await page.$$eval('.padbox.need', b => b.map(x => x.textContent));
  check('bifold: three widths, three heights and two diagonals, all red until entered, diagonals on the drawing (1.7, 1.16, 1.20)', red.join('|') === 'Top W|Middle W|Bottom W|Left H|Middle H|Right H|Diag A|Diag B' && !(await page.$('.diags')), red);
  await page.click('[data-padof="openW:wT"]');
  const picks = await page.$$eval('#pad .pk-whole button', b => b.map(x => x.textContent));
  check('the Quotation Utility picker opens: inches 12 to 72', picks[0] === '12' && picks[picks.length - 1] === '72', picks);
  if(process.env.SHOTS){ await page.screenshot({path:path.join(process.env.SHOTS, 'fm-pick-inches.png')});
    await page.click('#pad [data-pk="w48"]'); await page.screenshot({path:path.join(process.env.SHOTS, 'fm-pick-eighths.png')}); }
  await page.click('#pad [data-pk="cancel"]');
  await shot('fm-door-red.png');
  // 1.10: tap the first, then each of the six opens by itself, labelled
  const inPad = async v => {
    await page.waitForSelector('#pad');
    const w = Math.floor(v), e = Math.round((v - w) * 8);
    if(await page.$('#pad [data-pk="w' + w + '"]')){ await page.click('#pad [data-pk="w' + w + '"]'); await page.click('#pad [data-pk="pf' + e + '"]'); }
    else { await page.click('#pad [data-pk="manual"]'); for(const k of String(w)) await page.click('#pad [data-pk="' + k + '"]');
      if(e) await page.click('#pad [data-pk="f' + e + '"]'); await page.click('#pad [data-pk="done"]'); }
    await page.waitForTimeout(150);
  };
  const labels = [];
  await page.click('[data-padof="openW:wT"]');
  for(const v of [49, 48.5, 49.25, 80.5, 80.25, 80.75]){ await page.waitForSelector('#pad'); labels.push(await page.innerText('#pad .pad-head b')); await inPad(v); }
  // 1.16, Andrew 14 Dec: then the two diagonals, typed on the number pad; 3/4" apart is out of square
  const typeIn = async v => { const w = Math.floor(v), e = Math.round((v - w) * 8);
    for(const k of String(w)) await page.click('#pad [data-pk="' + k + '"]'); if(e) await page.click('#pad [data-pk="f' + e + '"]');
    await page.click('#pad [data-pk="done"]'); await page.waitForTimeout(150); };
  for(const v of [93.5, 94.25]){ await page.waitForSelector('#pad'); labels.push(await page.innerText('#pad .pad-head b')); await typeIn(v); }
  check('the six then the two diagonals open one after another, each labelled', labels.join('|') === 'Width at the Top, 1 of 8|Width in the Middle, 2 of 8|Width at the Bottom, 3 of 8|Height on the Left, 4 of 8|Height in the Middle, 5 of 8|Height on the Right, 6 of 8|Diagonal, Top Left to Bottom Right, 7 of 8|Diagonal, Top Right to Bottom Left, 8 of 8', labels);
  check('the pad closes after the last diagonal', !(await page.$('#pad')), null);
  check('diagonals 3/4" apart: both red, out of square warning (1.16)', (await page.$$('.three .padbox.dg.need')).length === 2 && /Out of square: the diagonals are 93\.5" and 94\.25", 0\.75" apart/.test(await page.innerText('#square')), await page.innerText('#app'));
  await page.click('[data-padof="openW:dgB"]'); await page.waitForSelector('#pad'); await typeIn(93.75);
  await page.waitForTimeout(100); if(await page.$('#pad')) await page.click('#pad [data-pk="cancel"]');
  check('1/4" apart is square: no warning, not red', !(await page.$('.three .padbox.dg.need')) && !(await page.innerText('#square')).trim(), await page.innerText('#square'));
  const flag = await page.innerText('#diffs');
  const used = await page.$$eval('.three .padbox.used', b => b.map(x => x.textContent));
  check('the sizes used are green on the drawing (48 1/2 and 80 1/4)', used.join('|') === '48 1/2"|80 1/4"', used);
  check('bifold uses the narrowest width (48.5) and shortest height (80.25)', /48 1\/2" x 80 1\/4"|48\.5" x 80\.25"/.test(await page.innerText('#app')), await page.innerText('#app'));
  check('a width 1" off the first measure is flagged', /Opening width 48\.5" against 47\.5"/.test(flag), flag);
  await page.click('[data-set="open"][data-v="L"]');
  await page.click('[data-set="handle"][data-v="ok"]');
  await shot('fm-3-door1.png');
  check('door 1 done', /This door is done/.test(await page.innerText('#app')), await page.innerText('#app'));
  await page.click('#dock .primary');                            // Next door (3)
  check('next door is door 3 (contract number kept)', /Door 3, Bed 1/.test(await page.innerText('#app')), await page.innerText('#app'));
  // 1.22: a single swing takes the measured opening; the slab is worked out by the slab size rules
  check('single swing: opening width and height boxes, no slab chips', !!(await page.$('[data-padof="openW"]')) && !!(await page.$('[data-padof="openH"]')) &&
    !(await page.$('[data-set="slabW"]')) && !(await page.$('[data-set="doorH"]')) && !(await page.$('[data-set="astragal"]')), null);
  await size('openW', 32.25); await size('openH', 85);
  const slabLine = await page.evaluate(() => [...document.querySelectorAll('.kv span')].map(x => x.textContent).join('|'));
  check('opening 32 1/4 x 85 makes a 32 x 84 slab (0.4 over a stock width hangs uncut, up to 3/4 extra floor gap)', /32" x 84"/.test(slabLine), slabLine);
  await page.click('[data-set="floorReveal"][data-v="0.2500"]');
  check('a 1/4 floor reveal on 85 still 84 (84.66 door, 0.66 gap)', /32" x 84"/.test(await page.innerText('#app')), null);
  await page.click('[data-set="floorReveal"][data-v="0.5000"]');
  // 1.23, Andrew 16 Dec: more than 0.400 over a width or 1" over a height moves up a size, flagged
  await size('openW', 30.5); await size('openH', 81.25);
  const up = await page.innerText('#app');
  check('30 1/2 x 81 1/4 moves up to 32 x 84 with both flags', /32" x 84"/.test(up) && /Width 30 1\/2" is 0\.5" over 30", more than 0\.400", so the slab moved up to 32"/.test(up) && /Height 81 1\/4" is 1\.25" over 80", more than 1", so the slab moved up to 84"/.test(up), up.slice(0, 1500));
  await size('openW', 30.375); await size('openH', 81);
  const keep = await page.innerText('#app');
  check('30 3/8 x 81 stays 30 x 80, no flag', /30" x 80"/.test(keep) && !/moved up/.test(keep), keep.slice(0, 1500));
  await size('openW', 32.25); await size('openH', 85);
  check('a swing slab is now asked swing, hinges, backset and handle (1.6)', !!(await page.$('[data-set="hQty"]')) && !!(await page.$('[data-set="lock"]')), null);
  const hs = await page.$$eval('[data-set="hinge"][data-part="size"]', b => b.map(x => x.textContent));
  const bs = await page.$$eval('[data-set="hBackset"]', b => b.map(x => x.textContent));
  check('hinge sizes and backsets are the library\'s (3 to 4 1/2, 0.1563 to 0.3125)', hs.join() === '3 Inch,3 1/2 Inch,4 Inch,4 1/2 Inch' && bs.join() === '0.1563,0.1875,0.2188,0.2500,0.2813,0.3125', [hs, bs]);
  check('a swing slab is NOT asked the swing direction, only pre hung (1.8)', !(await page.$('[data-set="swing"]')), null);
  await page.click('[data-set="hQty"][data-v="2"]');
  await page.click('[data-set="hinge"][data-part="size"][data-v="3.0"]');
  await page.click('[data-set="hBackset"][data-v="0.1875"]');
  // 1.15, Andrew 14 Dec: the floor reveal (gap under the door) as quick picks, 1/2 unless picked
  const fr = await page.$$eval('[data-set="floorReveal"]', b => b.map(x => x.textContent + (x.classList.contains('on') ? '*' : '')));
  check('floor reveal quick picks, 1/2 on until picked (1.15)', fr.join() === '1/4",3/8",1/2"*,5/8",3/4",1"', fr);
  await page.click('[data-set="floorReveal"][data-v="0.7500"]');
  await page.click('[data-set="lock"][data-v="None"]');
  await page.click('[data-set="handle"][data-v="changed"]');
  await page.selectOption('[data-h="handleType"]', 'Privacy');
  await page.selectOption('[data-h="hwColour"]', 'Satin Nickel');
  // a photo of door 3
  const [chooser] = await Promise.all([page.waitForEvent('filechooser'), page.click('[data-ccam="door"]')]);
  await chooser.setFiles(path.join(DIR, 'icon-192.png'));
  await page.waitForFunction(() => !document.getElementById('ccam-badge'), null, {timeout:10000}).catch(() => {});
  await page.waitForTimeout(500);
  await shot('fm-4-door3.png');
  await page.click('#dock .primary');                            // door 5, the pre hung
  check('the pre hung door asks swing and hinges', /Door 5, Den/.test(await page.innerText('#app')) && !!(await page.$('[data-set="hQty"]')), null);
  await size('openW', 32.25); await size('openH', 81);
  await page.click('[data-set="swing"][data-v="RI"]');
  await page.click('[data-set="hQty"][data-v="3"]');
  await page.click('[data-set="hinge"][data-part="size"][data-v="3.5"]');
  await page.click('[data-set="hinge"][data-part="rad"][data-v="0.6250"]');
  await page.click('[data-set="handle"][data-v="ok"]');
  await page.click('#dock .primary');                            // Review and Confirm
  const conf = await page.innerText('#app');
  await shot('fm-5-confirm.png');
  check('confirm lists the changes', /Opening width 47\.5" to 48\.5"/.test(conf) && /Door height 80" to 84"/.test(conf) && /Swing Left Out to Right In/.test(conf) && /Handle changed to Privacy, Satin Nickel/.test(conf), conf);
  check('confirm shows door 1 in red', /has a size far from the first measurement: 1/.test(conf), conf);
  // 1.29: a hardware change is a change order, so Confirm waits for the customer's signature
  check('confirm waits for the customer to sign for the hardware change (1.29)',
    await page.$eval('[data-confirm]', x => x.disabled) && /The customer signs for the hardware change first/.test(conf), null);
  // signed at the house (the sign off screen itself is tested below and in final-measure-change-order.js)
  await page.evaluate(() => {
    const fm = state.order.form.finalMeasure = state.order.form.finalMeasure || {};
    fm.colourSignOff = {name:'Mary Smith', at:new Date().toISOString(), sig:'data:image/png;base64,iVBORw0KGgo=', colours:[],
      hardware: hwChanges().map(h => Object.assign({opening:h.opening}, h.pick))};
    render(); });
  await page.click('#ck'); await page.click('[data-confirm]');
  await page.waitForTimeout(800);
  // 1.29.1: saved, so the screen turns green (Order Submitted) and goes back to the job list
  check('green Order Submitted screen after confirming (1.29.1)', /Order Submitted/.test(await page.innerText('#submitted').catch(() => '')), null);
  await page.click('#submitted'); await page.waitForSelector('[data-open="m1"]');
  await page.click('[data-open="m1"]'); await page.waitForSelector('#dock');
  const last = patches[patches.length - 1] || {form:{rows:[]}};
  const r1 = last.form.rows.find(r => r.opening === '1'), r3 = last.form.rows.find(r => r.opening === '3');
  check('door 1 width is the narrowest of the three (48.5), sold size kept as read', r1 && r1.width === 48.5 && r1.final.wT === "49" && r1.asRead.width === 47.5 && r1.final.open === 'L', r1);
  const r5 = last.form.rows.find(r => r.opening === '5');
  check('door 3 (slab) gets slab 32 x 84, 2 hinges 3 Inch 0.25 R, no swing asked', r3 && r3.final.slabW === '32' && r3.height === 84 && r3.hQty === '2' && r3.hSize === '3 Inch 0.25 R' && !r3.final.swing, r3);
  const [dl2] = await Promise.all([page.waitForEvent('download'), page.evaluate(() => prolinerDownload())]);
  const px = fs.readFileSync(await dl2.path(), 'utf8'), m3 = (px.match(/<Measurement Name="3">[\s\S]*?<\/Measurement>/) || [''])[0],
        m5 = (px.match(/<Measurement Name="5">[\s\S]*?<\/Measurement>/) || [''])[0];
  if(process.env.SHOTS) fs.writeFileSync(path.join(process.env.SHOTS, 'fm-after.xml'), px);
  check('XML door 3: Carpet, reveal 0.0938, floor 0.75 as picked, 2 hinges 3.0_R0.2500 backset 0.1875, lock None, Left In',
    /<FloorReference>Carpet</.test(m3) && /<Reveal>0\.0938</.test(m3) && /<FloorReveal>0\.7500</.test(m3) && /<Quantity>2<\/Quantity>\s*<Backset>0\.1875<\/Backset>\s*<Type>3\.0_R0\.2500</.test(m3) &&
    /<Type>None<\/Type>/.test(m3) && /<Handing>Left</.test(m3) && /<SwingDirection>Inside</.test(m3) && /<Location>Bed 1</.test(m3), m3);
  check('pre hung door 5 is not in the file', !m5, m5);
  await page.evaluate(() => localStorage.setItem('fm:plLib', 'gidc'));
  const [dl3] = await Promise.all([page.waitForEvent('download'), page.evaluate(() => prolinerDownload())]);
  const g3 = fs.readFileSync(await dl3.path(), 'utf8');
  check('GIDC file door 3 after the final measure: 2 hinges, backset 0.1875, 3 Inch 0.25 R, Side Right, blank 32x84',
    /<Quantity>2<\/Quantity>\s*<Backset>0\.1875<\/Backset>\s*<Type>3 Inch 0\.25 R<\/Type>\s*<Measure>Yes<\/Measure>\s*<Side>Right</.test(g3) && /<BlankDoorWxH_WxH>32x84</.test(g3) && /<FloorReveal>0\.7500</.test(g3) && /<Reveal>0\.0940</.test(g3), g3.slice(0, 2500));
  check('door 5 (pre hung) gets 3 hinges 3.5 Inch 0.625 R, Right In', r5 && r5.hQty === '3' && r5.hSize === '3.5 Inch 0.625 R' && r5.final.swing === 'RI', r5);
  check('what the office typed meanwhile is kept', r3 && r3.pinStop === 'office typed this', r3 && r3.pinStop);
  check('door numbers unchanged', last.form.rows.map(r => r.opening).join() === '1,3,5', last.form.rows.map(r => r.opening));
  check('confirmed by the tech, changes recorded', last.form.finalMeasure && last.form.finalMeasure.confirmedBy === 'Kevin Tech' && last.form.finalMeasure.changes.length === 3, last.form.finalMeasure);
  check('photo sent to CompanyCam as Opening 3 Bed 1, Final Measure, with GPS', photos.length === 1 && photos[0].label === 'Opening 3 Bed 1' && photos[0].note === 'Final Measure' && photos[0].kind === 'door' && photos[0].job === 'j-signed' && photos[0].lat > 44 && photos[0].img > 100, photos);
  check('the measurement job is never written (original measurements untouched)', !jobTouched.some(x => !/^GET/.test(x)), jobTouched);
  // 1.7: door colours and the customer's sign off, from the Confirm screen
  await page.evaluate(() => { state.view = 'confirm'; render(); });
  await page.click('#dock [data-go="colours"]');
  const groups = await page.$$eval('[data-cset][data-v="ok"]', b => b.map(x => x.dataset.cset));
  await page.click('#dock [data-csave]');
  check('sign off refused until every colour is checked', /Door Colours/.test(await page.innerText('#app')), null);
  for(const g of groups.slice(1)) await page.click('[data-cset="' + g + '"][data-v="ok"]');
  await page.click('[data-cset="' + groups[0] + '"][data-v="change"]');
  const cols = await page.$$eval('[data-cto]', b => b.map(x => x.dataset.v));
  check('new colours are the Quotation Utility paint colours (1.11)', cols.join() === 'Pure White,Alabaster,Pearly White,Chantilly Lace,Decorators White,Expresso,STD White,Custom', cols);
  await page.click('[data-cto="' + groups[0] + '"][data-v="Chantilly Lace"]');
  await page.$eval('#sig', c => c.scrollIntoView({block:'center'})); await page.waitForTimeout(200);
  const box = await (await page.$('#sig')).boundingBox();
  await page.mouse.move(box.x + 20, box.y + 100); await page.mouse.down();
  for(let i = 1; i < 12; i++) await page.mouse.move(box.x + 20 + i * 20, box.y + 100 + (i % 2 ? -40 : 30));
  await page.mouse.up();
  await shot('fm-6-colours.png');
  await page.click('#dock [data-csave]'); await page.waitForTimeout(600);
  const lp = patches[patches.length - 1].form, so = lp.finalMeasure.colourSignOff || {};
  // 1.31, Andrew 20 Dec: the colour signed for at the house is the colour CHOSEN
  // (final.paintChosen and the line's colour at once), never a change order
  const changed = lp.rows.filter(r => (r.final || {}).paintChosen === 'Chantilly Lace' && !(r.final || {}).paintColour);
  check('sign off saved with name, signature and the colour chosen on the doors (1.31: no change order)', so.name === 'Mary Smith' && /^data:image\/png/.test(so.sig || '') &&
    so.colours.length === groups.length && changed.length > 0 && changed.every(r => r.paintColour === 'Chantilly Lace'), {so: Object.assign({}, so, {sig: (so.sig || '').slice(0, 30)}), rows: lp.rows.map(r => [r.opening, r.paintColour])});
  // 1.11: Custom Colour, same as the dealer portal (code and name kept for the order)
  await page.click('#dock [data-go="job"]').catch(() => {});
  await page.evaluate(() => { state.view = 'colours'; render(); });
  // 1.31: the doors now show the colour chosen, so the sign off opens on Chantilly Lace
  await page.click('[data-cset="Chantilly Lace"][data-v="change"]').catch(() => {});
  await page.click('[data-cto="Chantilly Lace"][data-v="Custom"]');
  await page.click('#dock [data-csave]');
  check('custom colour refused until a code or name is typed', /Door Colours/.test(await page.innerText('#app')), null);
  await page.fill('[data-ccode]', 'SW 7005'); await page.fill('[data-ccustom]', 'Pure White');
  await page.click('#dock [data-csave]'); await page.waitForTimeout(600);
  const lc = patches[patches.length - 1].form, sc = lc.finalMeasure.colourSignOff || {};
  check('Measured By is the tech who saved (1.12)', !!(lc.finalMeasure || {}).measuredBy, lc.finalMeasure && lc.finalMeasure.measuredBy);
  check('custom colour saved: line Custom, code and name on the sign off', (sc.custom || {}).code === 'SW 7005' && (sc.custom || {}).name === 'Pure White' &&
    sc.colours.some(x => x.to === 'Custom: SW 7005 Pure White') && lc.rows.some(r => (r.final || {}).paintChosen === 'Custom' && r.paintColour === 'Custom'), {custom: sc.custom, colours: sc.colours});
  // 1.7: the measured file comes back from the USB drive
  const measured = '<?xml version="1.0"?><ProlinerDoor Version="GIDC Options 5.0"><Project Name="SMITH 12"><Measurements>' +
    '<Measurement Name="3"><Interior><Style>Bed 1</Style></Interior><MeasurementData><BlankDoor Name="a" Type="Active" Width="30.2500" Height="80.0000"/></MeasurementData><BlankDoorWxH_WxH>30x79.75</BlankDoorWxH_WxH></Measurement>' +
    '<Measurement Name="9"><Interior/><BlankDoorWxH_WxH>24x80</BlankDoorWxH_WxH></Measurement></Measurements></Project></ProlinerDoor>';
  await page.setInputFiles('#pl-in', {name:'SMITH 12.xml', mimeType:'application/xml', buffer:Buffer.from(measured)});
  await page.waitForTimeout(600);
  const jt = await page.innerText('#app');
  const d3 = (patches[patches.length - 1].form.rows.find(r => r.opening === '3') || {}).final || {};
  check('measured file: door 3 blank 30 x 79.75 onto door 3, door 9 reported as not on the order',
    d3.slabW === '30' && d3.doorH === '79.75' && /Loaded SMITH 12\.xml/.test(jt) && /not on this order: 9/.test(jt), {d3, jt: jt.slice(0, 900)});
  check('no page errors', !errs.length, errs);
  await b.close(); srv.close(); process.exit(fails ? 1 : 0);
})();
