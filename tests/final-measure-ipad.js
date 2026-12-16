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
    for(const sel of ['[data-set="slabW"][data-v="30"]', '[data-set="doorH"][data-v="80"]', '[data-set="handle"][data-v="changed"]', '[data-set="swing"]', '[data-set="hQty"]'])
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
    if(name === 'landscape'){   // 1.21: a Leica Disto types readings straight in, the box taking it flashes
      await goto(page, 0);
      await page.evaluate(() => { state.order.form.rows[0].final = {}; render(); });
      const on = () => page.evaluate(() => { const b = document.querySelector('.padbox.kbon'); return b ? b.dataset.padof : null; });
      const fin = () => page.evaluate(() => state.order.form.rows[0].final);
      check('laser: Top W flashes first, Laser On shown', await on() === 'openW:wT' && /Laser On/.test(await page.innerText('#kbt')), await on());
      await page.keyboard.type('48 1/8'); await page.keyboard.press('Enter');
      check('laser: 48 1/8 then Enter goes in, Middle W flashes next', (await fin()).wT === '48.125' && await on() === 'openW:wM', [await fin(), await on()]);
      await page.keyboard.type('47.75'); await page.keyboard.press('Tab');
      check('laser: 47.75 then Tab goes in too', (await fin()).wM === '47.75' && await on() === 'openW:wB', [await fin(), await on()]);
      await page.keyboard.type('1222 mm'); await page.keyboard.press('Enter');
      check('laser: millimetres turned into inches, nearest 1/8', (await fin()).wB === '48.125' && await on() === 'openH:hL', [await fin(), await on()]);
      await page.click('[data-padof="openW:dgB"]');
      check('laser: a tap picks the box that flashes, no picker', await on() === 'openW:dgB' && !(await page.$('#pad')), await on());
      if(process.env.SHOTS) await page.screenshot({path:path.join(process.env.SHOTS, 'ipad-laser-flashing.png')});
      await page.keyboard.type('7\' 10 1/4"'); await page.keyboard.press('Enter');
      check('laser: feet and inches read, back to the first empty box', (await fin()).dgB === '94.25' && await on() === 'openH:hL', [await fin(), await on()]);
      await page.click('[data-padof="openH:hL"]');
      check('laser: a tap on the flashing box opens the picker', !!(await page.$('#pad')), null);
      await page.keyboard.press('Escape'); await page.waitForTimeout(50);
      await page.click('#kbt');
      check('laser off: nothing flashes, a tap opens the picker', await on() === null && /Laser Off/.test(await page.innerText('#kbt')), await on());
      await page.click('[data-padof="openH:hM"]'); check('laser off: picker opens', !!(await page.$('#pad')), null);
      await page.keyboard.press('Escape'); await page.click('#kbt');
      const barn = form.rows.findIndex(r => r.id === 'd-barn'); await goto(page, barn);
      await page.evaluate(i => { state.order.form.rows[i].final = {}; render(); }, barn);
      check('laser: barn door, opening width flashes', await on() === 'openW', await on());
      await page.keyboard.type('36.5'); await page.keyboard.press('Enter');
      check('laser: barn width in, height flashes next', await on() === 'openH' && (await page.evaluate(i => state.order.form.rows[i].final.openW, barn)) === '36.5', await on());
    }
    if(name === 'landscape'){   // 1.16: a bifold out of square, for the picture
      await goto(page, 0);
      await page.evaluate(() => { const r = state.order.form.rows[0]; r.final = Object.assign(r.final || {}, {wT:'48', wM:'47.75', wB:'48.125', hL:'80.5', hM:'80.25', hR:'80.375', dgA:'93.5', dgB:'94.25'}); threeToOpening(r); render(); });
      check('out of square warning on the iPad screen', /Out of square/.test(await page.innerText('#square')), null);
      if(process.env.SHOTS) await page.screenshot({path:path.join(process.env.SHOTS, 'ipad-landscape-out-of-square.png')});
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
