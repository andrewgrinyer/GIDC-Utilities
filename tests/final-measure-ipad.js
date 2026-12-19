// Final Measure 1.14 (Andrew 11 Dec): on a tablet (an iPad Air 2, 1024 x 768)
// everything for one door fits on the screen without scrolling, turned
// either way. The phone layout does not change. Fake Supabase, nothing
// leaves the machine. Opens each kind of door at iPad Air 2 size in both
// orientations (Safari bars taken off the height) and checks the page
// does not scroll; the iPhone 13 door screen must keep its old height.
//
//   node tests/final-measure-ipad.js      (SHOTS=dir saves pictures)
const { chromium, devices } = require(process.env.PLAYWRIGHT || 'playwright');
const path = require('path'), fs = require('fs'), http = require('http');
const DIR = path.join(__dirname, '..', 'final-measure');
const srv = http.createServer((q, r) => {
  let p = decodeURIComponent(q.url.split('?')[0]); if(p === '/') p = '/index.html';
  const f = path.join(DIR, p);
  if(!f.startsWith(DIR) || !fs.existsSync(f)){ r.statusCode = 404; return r.end('nf'); }
  r.setHeader('Content-Type', p.endsWith('.js') ? 'text/javascript' : p.endsWith('.png') ? 'image/png' : 'text/html'); r.end(fs.readFileSync(f));
}).listen(8742);
const form = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', 'sold-order-form.json'), 'utf8'));
const [bif, sw] = form.rows;
const add = (base, o, sold) => form.rows.push(Object.assign({}, base, o, {sold: Object.assign({}, base.sold, sold || {})}));
add(sw, {id:'d-dbl', opening:'4', location:'Linen', doorType:'Double Swing', width:30, asRead:{width:30, height:80}});
add(sw, {id:'d-ph', opening:'5', location:'Den', width:32.25, asRead:{width:32.25, height:80}}, {cond:'Rough Opening', openW:'32.25', openH:'81', swing:'LO'});
add(sw, {id:'d-dph', opening:'6', location:'Office', doorType:'Double Pre-Hung', width:60, asRead:{width:60, height:80}}, {openW:'61', openH:'82', swing:'LI'});
add(bif, {id:'d-bp', opening:'7', location:'Master Clst 2', doorType:'Bypass', qty:2});
add(bif, {id:'d-pk', opening:'9', location:'Ensuite', doorType:'Pocket', qty:1});
add(bif, {id:'d-dpk', opening:'10', location:'Dining', doorType:'Pocket', qty:2});
add(bif, {id:'d-pbf', opening:'11', location:'Hall Clst', doorType:'Premium Bifold', qty:2});
add(sw, {id:'d-barn', opening:'8', location:'Laundry', doorType:'Barn Door', width:36, asRead:{width:36, height:84}}, {openW:'36', openH:'84'});
add(bif, {id:'d-gdl', opening:'12', location:'Bed 2 Clst', doorType:'GDL ByPass', productType:'GDL', doorStyle:'Glissade Square Style 1', qty:2});   // 1.26
const ORDER = {id:'m1', dealer_id:'G1', order_ref:'Mary Smith', customer_name:'GRINYER', status:'draft', customer_addr:'12 Elm St',
  customer_city:'Barrie', door_count:form.rows.length, created_at:'2026-12-09T20:00:00Z', created_by_name:'Measurement app', form};
let fails = 0;
const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got).slice(0, 700))); if(!ok) fails++; };
// iPad Air 2 is 1024 x 768. Safari's address and tab bars take about 74 px off the
// height; the home screen app gets the whole screen less the 20 px status bar.
const SIZES = [['landscape', 1024, 694], ['portrait', 768, 950], ['home-screen-landscape', 1024, 748], ['home-screen-portrait', 768, 1004]];
(async () => {
  const b = await chromium.launch();
  const open = async (viewport, scale, extra) => {
    const ctx = await b.newContext(Object.assign({viewport, deviceScaleFactor:scale, hasTouch:true, isMobile:true}, extra || {}));
    const page = await ctx.newPage();
    const errs = []; page.on('pageerror', e => errs.push(e.message)); page.errs = errs;
    await page.route('https://baakegbtuygtldksmant.supabase.co/**', route => {
      const u = new URL(route.request().url());
      const j = x => route.fulfill({status:200, contentType:'application/json', body:JSON.stringify(x)});
      if(u.pathname === '/rest/v1/profiles') return j([{name:'Kevin Tech', role:null, measure_tech:true}]);
      if(u.pathname === '/rest/v1/rpc/gidc_fm_orders') return j([ORDER]);
      if(u.pathname === '/rest/v1/rpc/gidc_fm_order') return j(ORDER);
      if(u.pathname === '/rest/v1/rpc/gidc_fm_save') return j({saved:true, status:'draft'});
      return j([]);
    });
    await page.goto('http://localhost:8742/');
    await page.evaluate(() => localStorage.setItem('gidc:session', JSON.stringify({access_token:'x', refresh_token:'y', user:{id:'u1'}})));
    await page.goto('http://localhost:8742/');
    await page.waitForSelector('[data-open="m1"]');
    await page.click('[data-open="m1"]'); await page.waitForSelector('#dock');
    await page.click('#dock .primary');
    return {ctx, page};
  };
  // the worst case of each door: every chip row answered, the handle changed
  const fill = async (page, i) => {
    await page.evaluate(i => { const r = state.order.form.rows[i]; if(isSlab(r)){ r.final = Object.assign(r.final || {}, {openW:'30.25', openH:'81'}); applySlab(r); render(); } }, i);
    for(const sel of ['[data-set="handle"][data-v="changed"]', '[data-set="swing"]', '[data-set="hQty"]', '[data-set="bumpStops"][data-v="yes"]', '[data-set="bifoldTrim"][data-v="yes"]', '[data-set="miniValance"][data-v="yes"]'])
      { const e = await page.$(sel); if(e) await e.click({timeout:3000}).catch(err => console.log('CLICK FAIL ' + sel + ' door ' + i)); }
  };
  const goto = async (page, i) => { await page.evaluate(i => { const btn = document.createElement('button'); btn.dataset.door = i; document.body.appendChild(btn); btn.click(); btn.remove(); }, i); await page.waitForTimeout(80); };
  for(const [name, w, h] of SIZES){
    const {ctx, page} = await open({width:w, height:h}, 2);
    for(let i = 0; i < form.rows.length; i++){
      await goto(page, i); await fill(page, i); await page.evaluate(() => scrollTo(0, 0));
      const r = form.rows[i];
      const m = await page.evaluate(() => ({scroll: document.documentElement.scrollHeight, inner: innerHeight,
        dockTop: document.getElementById('dock').getBoundingClientRect().top,
        last: Math.max(...[...document.querySelectorAll('#app > *')].map(e => e.getBoundingClientRect().bottom))}));
      if(process.env.PROBE) console.log(name, r.opening, await page.evaluate(() => [...document.querySelectorAll('.tcol')].map(c => c.offsetHeight + ':' + [...c.children].map(x => x.offsetHeight + (x.classList.contains('cont') || x.classList.contains('swc') ? '[' + [...x.children].map(y => y.offsetHeight).join(',') + ']' : '')).join('+')).join(' | ') + ' H=' + (innerHeight - document.querySelector('.dgrid').getBoundingClientRect().top - document.getElementById('dock').offsetHeight - 8)));
      if(/pocket|premium/i.test(r.doorType) && name === 'landscape')
        check('door ' + r.opening + ' (' + r.doorType + ') is measured like a bifold: six sizes and two diagonals (1.16)', (await page.$$('.three .padbox:not(.dg)')).length === 6 && (await page.$$('.three .padbox.dg')).length === 2, null);
      check(name + ' door ' + r.opening + ' (' + r.doorType + ') fits with no scrolling', m.scroll <= m.inner + 1, m);
      if(process.env.SHOTS) await page.screenshot({path:path.join(process.env.SHOTS, 'ipad-' + name + '-door-' + r.opening + '.png')});
    }
    if(name === 'landscape'){   // 1.24: one laser field in the header takes every reading; the drawing sets the order
      await goto(page, 0);
      await page.evaluate(() => { state.order.form.rows[0].final = {}; render(); });
      const on = () => page.evaluate(() => { const b = document.querySelector('.padbox.kbon'); return b ? b.dataset.padof : null; });
      const kbf = () => page.evaluate(() => document.activeElement && document.activeElement.id === 'kbin');
      const fin = i => page.evaluate(i => state.order.form.rows[i].final, i || 0);
      const what = () => page.innerText('#kbwhat');
      check('laser: field in the header, Top W flashes, step 1 of 8 on the drawing', await page.isVisible('#kbin') && await on() === 'openW:wT' &&
        /1 of 8: Width at the Top/.test(await what()) && (await page.innerText('.three .lnum.now')) === '1' && /Left jamb to right jamb, at the top/.test(await page.innerText('.kbhint')), [await on(), await what()]);
      await page.click('[data-padof="openW:wT"]');
      check('laser: a tap on the flashing box readies the laser field, no picker', await kbf() && !(await page.$('#pad')), null);
      if(process.env.SHOTS) await page.screenshot({path:path.join(process.env.SHOTS, 'ipad-laser-start.png')});
      await page.keyboard.type('48 1/8'); await page.keyboard.press('Enter');
      check('laser: 48 1/8 then Enter goes in, the field keeps the cursor, Middle W next', (await fin()).wT === '48.125' && await kbf() && await on() === 'openW:wM' && /2 of 8/.test(await what()), [await fin(), await on()]);
      await page.keyboard.type('47.75'); await page.keyboard.press('Tab');
      check('laser: Tab works too', (await fin()).wM === '47.75' && await kbf() && await on() === 'openW:wB', [await fin(), await on()]);
      await page.keyboard.type('1222 mm'); await page.keyboard.press('Enter');
      check('laser: millimetres to inches, nearest 1/8', (await fin()).wB === '48.125' && await on() === 'openH:hL', [await fin(), await on()]);
      await page.click('[data-padof="openW:dgB"]');
      check('laser: a box further on cannot be picked, the order is kept', await on() === 'openH:hL' && /Follow the order: next is 4 of 8/.test(await page.innerText('#toast')), [await on(), await page.innerText('#toast')]);
      if(process.env.SHOTS) await page.screenshot({path:path.join(process.env.SHOTS, 'ipad-laser-flashing.png')});
      await page.click('[data-padof="openW:wT"]'); await page.keyboard.type('48'); await page.keyboard.press('Enter');
      check('laser: a measured box can be done again, then back to the next one', (await fin()).wT === '48' && await on() === 'openH:hL', [await fin(), await on()]);
      await page.keyboard.type('80 1/2'); await page.waitForTimeout(1300);
      check('laser: a reading with no Enter goes in once the laser stops sending', (await fin()).hL === '80.5' && await on() === 'openH:hM', [await fin(), await on()]);
      await page.click('[data-mclear]');
      check('clear: first tap asks again, nothing cleared', /Tap Again to Clear All 8/.test(await page.innerText('[data-mclear]')) && (await fin()).wT === '48', null);
      await page.click('[data-mclear]');
      const fc = await fin();
      check('clear: second tap empties all 8, back to step 1', !fc.wT && !fc.wM && !fc.wB && !fc.hL && !fc.dgB && !fc.openW && await on() === 'openW:wT' && !(await page.$('[data-mclear]')), [fc, await on()]);
      check('half the screen: the drawing card has a column of its own, half wide', await page.evaluate(() => { const c = document.querySelector('.three').closest('.tcol'); return c.children.length === 1 && c.offsetWidth > innerWidth * 0.45; }), null);
      await page.click('#kbt');
      check('laser off: field hidden, nothing flashes', !(await page.isVisible('#kbin')) && await on() === null && /Laser Off/.test(await page.innerText('#kbt')), await on());
      await page.click('[data-padof="openH:hM"]'); check('laser off: a tap opens the picker', !!(await page.$('#pad')), null);
      await page.keyboard.press('Escape'); await page.waitForTimeout(50); await page.click('#kbt');
      const barn = form.rows.findIndex(r => r.id === 'd-barn');
      await page.evaluate(i => { state.order.form.rows[i].final = {}; }, barn); await goto(page, barn);
      check('laser: next door, the field still has the cursor, opening width next', await kbf() && await on() === 'openW', await on());
      await page.keyboard.type('36.5'); await page.keyboard.press('Enter');
      check('laser: barn width in, height next', await on() === 'openH' && (await fin(barn)).openW === '36.5', await on());
      await page.evaluate(() => { state.order.form.rows[1].final = {}; }); await goto(page, 1);
      check('swing slab: opening width first, no slab chips', await on() === 'openW' && !(await page.$('[data-set="slabW"]')), await on());
      await page.keyboard.type('30 1/4'); await page.keyboard.press('Enter');
      await page.keyboard.type('81'); await page.keyboard.press('Enter');
      const f1 = await fin(1);
      check('swing slab: opening 30 1/4 x 81 gives slab 30 x 80', f1.openW === '30.25' && f1.openH === '81' && f1.slabW === '30' && f1.doorH === '80' && /30" x 80"/.test(await page.innerText('#app')), f1);
      if(process.env.SHOTS) await page.screenshot({path:path.join(process.env.SHOTS, 'ipad-laser-swing-done.png')});
      await page.evaluate(() => { if(document.activeElement) document.activeElement.blur(); });
    }
    if(name === 'landscape'){   // 1.16: a bifold out of square, for the picture
      await goto(page, 0);
      await page.evaluate(() => { const r = state.order.form.rows[0]; r.final = Object.assign(r.final || {}, {wT:'48', wM:'47.75', wB:'48.125', hL:'80.5', hM:'80.25', hR:'80.375', dgA:'93.5', dgB:'94.25'}); threeToOpening(r); render(); });
      check('out of square warning on the iPad screen', /Out of square/.test(await page.innerText('#square')), null);
      if(process.env.SHOTS) await page.screenshot({path:path.join(process.env.SHOTS, 'ipad-landscape-out-of-square.png')});
    }
    if(name === 'landscape'){   // 1.26, Andrew 16 Dec: door type options
      const idx = id => form.rows.findIndex(r => r.id === id), txt = () => page.innerText('#app');
      const six = {wT:'48.25', wM:'48', wB:'48.125', hL:'80.5', hM:'80.25', hR:'80.75', dgA:'93.5', dgB:'93.625'};
      const meas = async i => page.evaluate(([i, six]) => { const r = state.order.form.rows[i]; r.final = Object.assign({}, six); threeToOpening(r); touch(r); render(); }, [i, six]);
      await goto(page, idx('d-bp')); await meas(idx('d-bp'));
      let t = await txt();
      check('bypass: bump stops ON by default (1.29.1, Andrew 19 Dec), valance width = width at the top 48 1/4', /Bump stops/.test(t) && /Bump stop, left/.test(t) && /Valance width\s*48 1\/4"/.test(t), t.slice(0, 2000));
      await page.click('[data-set="bumpStops"][data-v="yes"]'); t = await txt();
      check('bypass bump stops on: left 79 3/4 and right 80 (heights less 3/4)', /Bump stop, left\s*79 3\/4"/.test(t) && /Bump stop, right\s*80"/.test(t), t.slice(0, 2000));
      if(process.env.SHOTS) await page.screenshot({path:path.join(process.env.SHOTS, 'ipad-bypass-options.png')});
      let f = await page.evaluate(i => state.order.form.rows[i].final, idx('d-bp'));
      check('bypass options kept on the order line (bumpStops, bumpL, bumpR, valanceW)', f.bumpStops === 'yes' && f.bumpL === '79.75' && f.bumpR === '80' && f.valanceW === '48.25', f);
      await goto(page, idx('d-gdl')); await meas(idx('d-gdl')); t = await txt();
      check('GDL bypass: no valance width, bump stops asked', !/Valance width/.test(t) && /Bump stops/.test(t), t.slice(0, 2000));
      await page.click('[data-set="bumpStops"][data-v="yes"]');
      check('GDL bump stops on: a typed Left and Right length, still to do until entered (1.27.3)', !!(await page.$('[data-padof="bumpL"]')) && !!(await page.$('[data-padof="bumpR"]')) && !(await page.$('[data-padof="bumpLen"]')) && /left bump stop length/.test(await txt()) && /right bump stop length/.test(await txt()), null);
      await page.evaluate(() => { localStorage.setItem('fm:kb', '0'); render(); });
      const typeLen = async (key, title, keys) => {
        await page.click('[data-padof="' + key + '"]'); await page.waitForSelector('#pad');
        check('GDL ' + title + ' opens the number pad, titled', new RegExp(title).test(await page.innerText('#pad .pad-head b')) && !!(await page.$('#pad [data-pk="7"]')), await page.innerText('#pad'));
        for(const k of keys) await page.click('#pad [data-pk="' + k + '"]'); await page.click('#pad [data-pk="done"]');
        await page.waitForTimeout(150); if(await page.$('#pad')) await page.click('#pad [data-pk="cancel"]');
      };
      await typeLen('bumpL', 'Bump stop length, left', ['7', '9', 'f4']);
      await typeLen('bumpR', 'Bump stop length, right', ['8', '0', 'f2']);
      t = await txt();
      if(process.env.SHOTS){ await page.waitForTimeout(4000); await page.screenshot({path:path.join(process.env.SHOTS, 'ipad-gdl-bump-stops.png')}); }
      f = await page.evaluate(i => state.order.form.rows[i].final, idx('d-gdl'));
      check('GDL bump stops left 79 1/2 and right 80 1/4 saved as bumpL / bumpR, no valance', f.bumpL === '79.5' && f.bumpR === '80.25' && f.bumpLen === undefined && f.valanceW === undefined, f);
      check('GDL bump stops no longer on the to do list', !/bump stop length/.test(t), t.slice(0, 2000));
      const gch = await page.evaluate(i => changes(state.order.form.rows[i]), idx("d-gdl"));
      check('GDL review reads "Bump stops left 79 1/2", right 80 1/4""', gch.some(c => c === 'Bump stops left 79 1/2", right 80 1/4"'), gch);
      f = await page.evaluate(i => { const r = state.order.form.rows[i]; r.final = {bumpStops:'yes', bumpLen:'78'}; touch(r); return r.final; }, idx('d-gdl'));
      check('a GDL saved by 1.26 to 1.27.2 with one length starts with it in both Left and Right', f.bumpL === '78' && f.bumpR === '78' && f.bumpLen === undefined, f);
      await goto(page, 0); await meas(0); t = await txt();
      check('bifold: trim and top mini valance asked, both off', /Bifold trim/.test(t) && /Top mini valance/.test(t) && !/Trim, left/.test(t), t.slice(0, 2000));
      await page.click('[data-set="bifoldTrim"][data-v="yes"]'); t = await txt();
      check('bifold trim on: left 80 1/2, right 80 3/4 (the heights)', /Trim, left\s*80 1\/2"/.test(t) && /Trim, right\s*80 3\/4"/.test(t), t.slice(0, 2000));
      await page.click('[data-set="miniValance"][data-v="yes"]');
      if(process.env.SHOTS) await page.screenshot({path:path.join(process.env.SHOTS, 'ipad-bifold-options.png')});
      f = await page.evaluate(() => state.order.form.rows[0].final);
      check('top mini valance: opening height used 79 1/2 (shortest 80 1/4 less 3/4)', f.openH === '79.5' && f.miniValance === 'yes', f);
      await page.click('[data-set="miniValance"][data-v="no"]');
      f = await page.evaluate(() => state.order.form.rows[0].final);
      check('mini valance off: back to 80 1/4', f.openH === '80.25', f);
      await goto(page, idx('d-barn')); t = await txt();
      if(process.env.SHOTS) await page.screenshot({path:path.join(process.env.SHOTS, 'ipad-barn-ledger.png')});
      check('barn: ledger board length 75 unless changed', /Ledger board length\s*75"/.test(t), t.slice(0, 2000));
      const ch = await page.evaluate(() => changes(state.order.form.rows[0]).concat(changes(state.order.form.rows.find(r => r.id === 'd-bp'))).join('|'));
      check('review lists the options', /Bifold trim left 80 1\/2", right 80 3\/4"/.test(ch) && /Bump stops left 79 3\/4", right 80"/.test(ch) && /Valance width 48 1\/4"/.test(ch), ch);
      await page.evaluate(() => { localStorage.removeItem('fm:kb'); render(); });
    }
    if(name === 'landscape'){   // turned over: the columns are set again for the new shape
      await page.setViewportSize({width:768, height:950}); await page.waitForTimeout(400);
      check('turned upright: two columns, no scrolling', await page.evaluate(() => document.querySelectorAll('.tcol').length === 2 && document.documentElement.scrollHeight <= innerHeight + 1), null);
    }
    check(name + ': no script errors', !page.errs.length, page.errs);
    await ctx.close();
  }
  // the phone keeps its layout: same door screen height as before 1.14
  const {ctx, page} = await open(devices['iPhone 13'].viewport, 3, {userAgent: devices['iPhone 13'].userAgent});
  const hs = [];
  for(let i = 0; i < form.rows.length; i++){ await goto(page, i); hs.push(await page.evaluate(() => document.documentElement.scrollHeight)); }
  console.log('iPhone door heights ' + hs.join(','));
  if(process.env.PHONE_HEIGHTS) check('iPhone door screens unchanged', hs.join(',') === process.env.PHONE_HEIGHTS, hs);
  if(process.env.SHOTS){ await goto(page, 1); await page.screenshot({path:path.join(process.env.SHOTS, 'iphone-door-3.png'), fullPage:true}); }
  await ctx.close();
  await b.close(); srv.close();
  console.log(fails ? fails + ' FAILED' : 'ALL PASS'); process.exit(fails ? 1 : 0);
})();
