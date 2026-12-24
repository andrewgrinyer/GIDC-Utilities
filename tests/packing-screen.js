// Packing screen (Tools 3.30) end to end: the real page, driven in Chromium
// at iPad size, talking to the REAL sql/packing.sql on the throwaway local
// Postgres (socket /tmp/pg, port 5499; run sql/tests/packing.sh first so the
// database "t" has the portal tables, cutting.sql and packing.sql). Never
// touches Supabase.
//   node tests/packing-screen.js [shots folder]
const { chromium } = require('playwright');
const { execFileSync } = require('child_process');
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..', 'tools-site');
const SHOTS = process.argv[2] || null;
const SHOP = "md5('manufacturing')::uuid", ADMIN = "md5('admin3')::uuid";
let AS = SHOP;   // Tools 3.116: who the page is signed in as

function sql(q, asShop) {
  const pre = asShop ? `set role authenticated; select set_config('request.jwt.claim.sub', ${AS}::text, false) \\g /dev/null\n` : '';
  return execFileSync('psql', ['-h', '/tmp/pg', '-p', '5499', '-U', 'postgres', '-X', '-q', '-tA', 't'], { input: pre + q + ';\n' }).toString().trim();
}
// the same, but a database error throws (to prove a refusal)
function sqlStrict(q) {
  const pre = `set role authenticated; select set_config('request.jwt.claim.sub', ${AS}::text, false) \\g /dev/null\n`;
  return execFileSync('psql', ['-h', '/tmp/pg', '-p', '5499', '-U', 'postgres', '-X', '-q', '-tA', '-v', 'ON_ERROR_STOP=1', 't'], { input: pre + q + ';\n', stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim();
}
const lit = s => "'" + String(s).replace(/'/g, "''") + "'";

// ---- fixture: two open pallets for one dealer
sql(`delete from pack_marks; delete from pallet_orders; delete from pallets; delete from dealer_orders`);
const dealer = sql(`select id from dealers where slug='SOUTHFLORIDA'`);
const HC = 'Hollow Core Moulded', SC = 'Solid Core Moulded';
const row = (opening, doorType, qty, width, height, productType, doorStyle, location) =>
  ({ opening, doorType, qty, width, height, productType, doorStyle, location, paintColour: 'Chantilly Lace' });
const portal = [
  { id: 'o-benech', pallet: 'P1', ref: 'SFD - Benech', access: 5001, rows: [
    row('1', 'Double Swing', 2, 30, 80, SC, 'Bowery 5 Panel Shaker', 'Primary Bed'),
    row('2', 'Single Swing', 1, 30, 80, SC, 'Bowery 5 Panel Shaker', 'Bed 2'),
    row('4', 'Bypass', 3, 96, 98, HC, 'Bowery 5 Panel Shaker', 'Master Closet'),
    row('5', 'Bifold', 1, 30, 81, HC, 'Bowery 5 Panel Shaker', 'Linen')] },
  { id: 'o-mason', pallet: 'P1', ref: 'SFD - Mason', access: 5002, rows: [
    row('3', 'Single Swing', 1, 30, 80, HC, 'Latitude 1 Panel Shaker', 'Bath'),
    row('7', 'Single Swing', 1, 24, 80, HC, 'Latitude 1 Panel Shaker', 'Furnace')] },
  { id: 'o-pattani', pallet: 'P1', ref: 'SFD - Pattani', access: null, rows: [
    row('1', 'Single Swing', 1, 28, 80, HC, 'Bowery 2 Panel Shaker', 'Powder')] },
  { id: 'o-other', pallet: 'P2', ref: 'SFD - Other', access: 5003, rows: [
    row('6', 'Single Swing', 1, 30, 80, HC, 'Bowery 2 Panel Shaker', 'Hall')] }
];
const uid = s => sql(`select md5(${lit(s)})::uuid`);
sql(`insert into pallets(id, dealer_id, name, built_on) values (${lit(uid('P1'))}, ${lit(dealer)}, 'SFD 1218-1', '2026-12-18'), (${lit(uid('P2'))}, ${lit(dealer)}, 'SFD 1218-2', '2026-12-18')`);
portal.forEach((o, i) => {
  sql(`insert into dealer_orders(id, dealer_id, order_ref, customer_name, status, access_order_id, form) values (${lit(uid(o.id))}, ${lit(dealer)}, ${lit(o.ref)}, ${lit(o.ref.replace('SFD - ', ''))}, 'ready_to_ship', ${o.access || 'null'}, ${lit(JSON.stringify({ rows: o.rows }))}::jsonb)`);
  sql(`insert into pallet_orders(order_id, pallet_id, position) values (${lit(uid(o.id))}, ${lit(uid(o.pallet))}, ${i + 1})`);
});
// ---- what the cutting server holds for them: Access lines and stickers
let pid = 30000, lid = 9500;
const STATUS = { '5001:4': 'Final QC Completed', '5001:1': 'Quality Hold', '5002:3': 'Primed', '5002:7': 'Ordered' };
let curOrder = 0;
function line(opening, type_id, n) {
  const ps = []; for (let i = 0; i < n; i++) ps.push({ id: ++pid, number: Number(opening), position: String.fromCharCode(65 + i), active: type_id === 2 ? i === 1 : false });
  return { id: ++lid, opening, type_id, qty: n, status: STATUS[curOrder + ':' + opening] || 'Painted', panels: ps };
}
const access = [
  { order_id: 5001, order_no: 'SFD 1218', client: 'Benech', cut_date: '2026-12-15', lines: [(curOrder = 5001, 0) || line('1', 2, 2), line('2', 1, 1), line('4', 4, 3), line('5', 3, 2)] },
  { order_id: 5002, order_no: 'SFD 1219', client: 'Mason', cut_date: '2026-12-15', lines: [(curOrder = 5002, 0) || line('3', 1, 1), line('7', 1, 1)] },
  { order_id: 5003, order_no: 'SFD 1220', client: 'Other', cut_date: '2026-12-15', lines: [line('6', 1, 1)] }
];
sql(`set role service_role; select cut_load(${lit(JSON.stringify(access))}::jsonb, '2026-10-01', '2027-01-30') \\g /dev/null`);
const L = (o, op) => access.find(a => a.order_id === o).lines.find(l => l.opening === op).panels.map(p => p.id);

function rest(url, body) {
  const u = new URL(url), p = u.pathname;
  if (p.startsWith('/rest/v1/rpc/')) {
    const fn = p.slice(13), a = JSON.parse(body || '{}');
    const args = Object.keys(a).map(k => `${k} => ${a[k] === null ? 'null' : typeof a[k] === 'number' ? a[k] : lit(a[k])}`).join(', ');
    return sql(`select to_json(${fn}(${args}))`, true);
  }
  const table = p.slice(9), cols = u.searchParams.get('select') || '*';
  return sql(`select coalesce(json_agg(x), '[]') from (select ${cols} from ${table}) x`, true);
}

(async () => {
  const fails = [];
  const ok = (c, m) => { console.log((c ? 'ok   ' : 'FAIL ') + m); if (!c) fails.push(m); };
  const b = await chromium.launch();
  const page = await b.newPage({ viewport: { width: 1180, height: 820 }, deviceScaleFactor: SHOTS ? 2 : 1, hasTouch: true });
  page.on('pageerror', e => fails.push('page error: ' + e.message));
  page.on('dialog', d => d.accept());
  await page.route('**/*', async r => {
    const u = new URL(r.request().url());
    if (u.hostname === 'api.test') return r.fulfill({ status: 200, contentType: 'application/json', body: rest(u.href, r.request().postData()) });
    if (u.pathname === '/gate.js') return r.fulfill({ contentType: 'text/javascript', body:
      "window.GIDCAuth={load:function(){},api:function(p,o){o=o||{};return fetch('https://api.test'+p,{method:o.method||'GET',body:o.body});}};" });
    if (u.pathname === '/guard.js') return r.fulfill({ contentType: 'text/javascript', body: '' });
    const f = path.join(ROOT, u.pathname.endsWith('/') ? u.pathname + 'index.html' : u.pathname);
    if (fs.existsSync(f)) return r.fulfill({ path: f });
    return r.fulfill({ status: 404, body: '' });
  });
  const shot = async n => { if (SHOTS) await page.screenshot({ path: path.join(SHOTS, n) }); };
  const scan = async code => { await page.keyboard.type(String(code)); await page.keyboard.press('Enter'); await page.waitForTimeout(900); };
  const toast = () => page.textContent('#toast');
  const nextNo = async () => (await page.textContent('.next .pk')).trim();
  const rows = () => page.$$eval('tr[data-row]', e => e.map(x => x.children[0].textContent + ' ' + x.children[1].textContent + ' ' + x.children[2].textContent));

  await page.goto('https://tools.test/packing-screen/');
  await page.waitForSelector('.o');
  const names = await page.$$eval('.side .o .n', e => e.map(x => x.textContent));
  ok(names.length === 2, 'two open pallets listed: ' + names.join(' | '));
  ok(/Pick a pallet/.test(await page.textContent('.pane')), 'no pallet open at the start');

  // a scan with no pallet open opens the door's pallet
  const seq = await (async () => { await page.click('.side .o'); await page.waitForTimeout(300); return rows(); })();
  console.log('     packing order: ' + seq.join(', '));
  ok(seq.length === 11, '11 packing list rows: 2 double swing leaves, single, 3 bypass, bifold pair, 2 Mason, Pattani, then the bifold track');
  ok(/^11 SFD - Benech 5AB/.test(seq[10]), 'the bifold track comes last, named 5AB: ' + seq[10]);
  ok(/Bifold Tracks/.test(await page.textContent('#list')), 'the tracks have their own band');
  ok(/^1 SFD - Benech 4A/.test(seq[0]) && /^2 SFD - Benech 4B/.test(seq[1]), 'tallest band first: the 96 bypass doors at the bottom');
  const st = await page.$$eval('tr[data-row]', e => e.map(x => x.children[1].textContent.replace('SFD - ', '') + ' ' + x.children[2].textContent + '=' + x.children[9].textContent));
  console.log('     statuses: ' + st.join(', '));
  ok(st.includes('Benech 4A=QC Passed') && st.includes('Benech 1A=Quality Hold') && st.includes('Mason 3=Primed') && st.includes('Mason 7=Ordered') && st.includes('Benech 2=Painted') && st.includes('Pattani 1='),
     'Status column: QC Passed, Quality Hold, Primed, Access status before cut, Painted, blank with no sticker');
  // a shop mark newer than Access moves the status (Finishing screen sanded the Ordered door? no: QC pass on a Painted door)
  sql(`insert into finish_marks(step, how, access_order_id, door_order_id, panel_id, by_name) values ('qc_pass','hand',5001,${access[0].lines[1].id},${access[0].lines[1].panels[0].id},'Kevin')`);
  sql(`update pack_state set revision = revision + 1`);
  await page.waitForTimeout(5000);
  const st2 = await page.$$eval('tr[data-row]', e => e.map(x => x.children[1].textContent.replace('SFD - ', '') + ' ' + x.children[2].textContent + '=' + x.children[9].textContent));
  ok(st2.includes('Benech 2=QC Passed'), 'a QC pass from the Finishing screen shows as QC Passed');
  await shot('9-door-status.png');
  ok(/No Access stickers found for SFD - Pattani/.test(await page.textContent('.pane')), 'warns that Pattani has no Access stickers');

  // Tools 3.39 (Andrew 20 Dec): Waiting for Clearance until an admin clears it on the portal
  ok(/Waiting for Clearance/.test(await page.textContent('.side .o.on')) && /Waiting for Clearance/.test(await page.textContent('.next')), 'not cleared: Waiting for Clearance on the list and the pane');
  await shot('10-waiting-for-clearance.png');
  await scan(L(5001, '4')[0]);
  ok(/Waiting for Clearance/.test(await toast()) && sql(`select count(*) from pack_marks`) === '0', 'a scan on an uncleared pallet is refused, nothing ticked: ' + await toast());
  await page.click('tr[data-row] [data-pass="on"]'); await page.waitForTimeout(500);
  ok(sql(`select count(*) from pack_marks`) === '0', 'a tap on an uncleared pallet ticks nothing');
  sql(`update pallets set cleared_at = now(), cleared_by = 'Andrew'; update pack_state set revision = revision + 1`);
  await page.waitForTimeout(5000);
  ok(!/Waiting for Clearance/.test(await page.textContent('.side .o.on')) && (await nextNo()) === '1', 'cleared on the portal: the screen opens for loading within seconds');

  // load in order
  await scan(L(5001, '4')[0]);
  ok(/on the pallet/.test(await toast()) && (await nextNo()) === '2', 'scan 4A ticks row 1, next is 2: ' + await toast());
  await scan(L(5001, '4')[0]);
  ok(/Already on/.test(await toast()), 'second scan of the same door: already on');
  await scan(L(5001, '4')[2]);
  ok(/Not next: 2 should go before 3/.test(await toast()), 'out of order is ticked but flagged: ' + await toast());
  ok((await page.$$('.flag')).length === 1, 'the row shows Out of order');
  await scan(L(5003, '6')[0]);
  ok(/NOT on this pallet. It belongs to SFD 1218-2/.test(await toast()), 'a door from the other pallet is refused: ' + await toast());
  await shot('8-wrong-pallet-built.png');
  await scan('99999');
  ok(/not on any open pallet/.test(await toast()), 'an unknown sticker is refused');
  await page.click('tr.cur [data-pass="on"]'); await page.waitForTimeout(700);
  ok(/Only a door with no sticker/.test(await toast()) && (await nextNo()) === '2', 'tapping a door that has a sticker is refused: ' + await toast());
  // an order added on the portal takes the clearance off at once (trigger), back on when cleared again
  sql(`insert into dealer_orders(id, dealer_id, order_ref, status, form) values (md5('late')::uuid, ${lit(dealer)}, 'SFD - Late', 'ready_to_ship', '{"rows":[]}'::jsonb); insert into pallet_orders(order_id, pallet_id, position) values (md5('late')::uuid, ${lit(uid('P1'))}, 9)`);
  await page.waitForTimeout(5000);
  ok(/Waiting for Clearance/.test(await page.textContent('.next')) && /2 already on stay ticked/.test(await page.textContent('.next')), 'an order added after clearing: Waiting for Clearance again, ticks kept');
  sql(`delete from pallet_orders where order_id = md5('late')::uuid; delete from dealer_orders where id = md5('late')::uuid; update pallets set cleared_at = now(); update pack_state set revision = revision + 1`);
  await page.waitForTimeout(5000);
  await scan(L(5001, '4')[1]);
  // the rest of the loading in packing list order
  const order = await page.$$eval('tr[data-row]', e => e.map(x => x.getAttribute('data-row')));
  await shot('5-loading-built.png');
  // bifold: one panel gives 1/2, the second ticks it
  const bif = L(5001, '5');
  await scan(bif[0]);
  ok(/1 of 2 panels/.test(await toast()), 'first bifold panel: 1 of 2 panels: ' + await toast());
  await scan(bif[1]);
  ok(/on the pallet\./.test(await toast()) && !/of 2 panels/.test(await toast()), 'second bifold panel ticks the row');
  // double swing: the active leaf (Access active) is A
  await scan(L(5001, '1')[1]);
  ok(/Benech 1A/.test(await toast()), 'the active leaf sticker ticks 1A: ' + await toast());
  await scan(L(5001, '1')[0]);
  ok(/Benech 1P/.test(await toast()), 'the passive leaf sticker ticks 1P');
  await scan(L(5001, '2')[0]); await scan(L(5002, '3')[0]); await scan(L(5002, '7')[0]);
  ok(/Pattani/.test(await page.textContent('.next .who')), 'only Pattani is left, with no sticker');
  // a door with a sticker cannot be ticked by hand
  // Pattani by hand
  await page.click('tr.cur [data-pass="on"]'); await page.waitForTimeout(900);
  ok(/Next: 11/.test(await toast()), 'after the doors, the track is next: ' + await toast());
  ok(/Bifold Track 5AB/.test(await page.textContent('.next .who')) && /GOES ON LAST/.test(await page.textContent('.next')), 'the Next box names the track 5AB, goes on last');
  await shot('12-bifold-track-next.png');
  const TRK = access[0].lines[3].id + 'T1';
  await page.click('tr.cur [data-pass="on"]'); await page.waitForTimeout(700);
  ok(/Scan the sticker/.test(await toast()), 'a track with a sticker cannot be ticked by hand');
  await scan(TRK);
  ok(/All 11 on/.test(await toast()), 'the track sticker ' + TRK + ' goes on last: all 11 on: ' + await toast());
  ok(/Every door is on/.test(await page.textContent('.next')), 'the screen switches to the check scan');

  // check scan, any order
  const all = [...L(5002, '7'), ...L(5001, '4'), ...L(5001, '1'), ...L(5001, '2'), ...bif, ...L(5002, '3')];
  for (const s of all.slice(0, 6)) await scan(s);
  await scan(all[0]);
  ok(/Already checked/.test(await toast()), 'a second check of the same door: already checked');
  await shot('6-check-scan-built.png');
  for (const s of all.slice(6)) await scan(s);
  await scan(TRK);
  ok(/1 left/.test(await toast()), 'one left (Pattani, no sticker): ' + await toast());
  await page.waitForTimeout(300);
  const pat = await page.$$eval('tr[data-row]', e => e.filter(x => /Pattani/.test(x.textContent)).map(x => x.getAttribute('data-row')));
  await page.click(`tr[data-row="${pat[0]}"] [data-pass="check"]`); await page.waitForTimeout(1500);
  ok(/is packed/.test(await toast()), 'last check packs the pallet: ' + await toast());
  ok(sql(`select packed_at is not null from pallets where name = 'SFD 1218-1'`) === 't', 'the portal pallet has a Packed time');
  ok(/Packed/.test(await page.textContent('.side .o.on')), 'the pallet list shows Packed');
  // Tools 3.40 (Andrew 20 Dec): once packed, the screen asks for the weight
  ok(/Weigh It/.test(await page.textContent('.side .o.on')) && !!(await page.$('#wt')), 'packed: Packed, Weigh It chip and a weight box');
  ok(await page.evaluate(() => document.activeElement && document.activeElement.id === 'wt'), 'the weight box has the cursor');
  await page.keyboard.type('41');
  await page.waitForTimeout(5200);   // the screen redraws itself meanwhile
  ok(await page.inputValue('#wt') === '41' && await page.evaluate(() => document.activeElement.id === 'wt'), 'what is typed survives the screen redrawing');
  await page.keyboard.type('2.5');
  await shot('11-weigh-the-pallet.png');
  await page.keyboard.press('Enter'); await page.waitForTimeout(1200);
  ok(/weighs 412.5 lbs/.test(await toast()), 'Enter saves it: ' + await toast());
  ok(sql(`select weight_lbs || ' ' || weight_by from pallets where name = 'SFD 1218-1'`) === '412.5 Kevin', 'kept on the portal pallet with who typed it');
  ok(/Weight 412.5 lbs/.test(await page.textContent('.next')) && /Packed/.test(await page.textContent('.side .o.on')) && !/Weigh It/.test(await page.textContent('.side .o.on')), 'shows the weight; chip back to Packed');
  await page.click('[data-wtedit]'); await page.fill('#wt', '9'); await page.click('[data-wtsave]'); await page.waitForTimeout(900);
  ok(/20 to 5000/.test(await toast()) && sql(`select weight_lbs from pallets where name = 'SFD 1218-1'`) === '412.5', 'a silly weight is refused, the old one stays');
  await page.click('[data-wtcancel]'); await page.waitForTimeout(300);
  await shot('7-packed-built.png');
  await scan(L(5001, '2')[0]);
  ok(/already packed/.test(await toast()), 'scanning a packed pallet says so');
  await page.click('[data-undo]'); await page.waitForTimeout(1200);
  ok(sql(`select packed_at is null from pallets where name = 'SFD 1218-1'`) === 't', 'Undo last opens the pallet again');
  ok(/Check scan/.test(await page.textContent('.side .o.on')), 'back to the check scan');

  // Tools 3.116 (Andrew 23 Dec): admin override for a sticker that will not scan
  const r2 = (await page.$$eval('tr[data-row]', e => e.filter(x => /Bed 2/.test(x.textContent)).map(x => x.getAttribute('data-row'))))[0];
  ok(!!r2, 'row for opening 2 found');
  await page.click(`tr[data-row="${r2}"] [data-pass="check"]`); await page.waitForTimeout(1200);   // the shop takes its check back
  await page.click(`tr[data-row="${r2}"] [data-pass="check"]`); await page.waitForTimeout(600);
  ok(/Scan the sticker/.test(await toast()) && !(await page.$('#ovr.show')), 'the shop login: a stickered door cannot be ticked by hand and sees no override: ' + await toast());
  ok(!/Admin:/.test(await page.textContent('.foot')), 'the shop login: no admin hint');
  ok(/Only an admin/.test(sql(`select pack_mark((select id from pallets where name = 'SFD 1218-1'), 'check', ${lit(r2)}, null, ${L(5001, '2')[0]}, null)->>'message'`, true)), 'the database refuses a hand tick of a sticker from the shop');
  ok(/Not allowed/.test((() => { try { sqlStrict(`select pack_override((select id from pallets where name = 'SFD 1218-1'), 'check', ${lit(r2)}, null, ${L(5001, '2')[0]})`); return ''; } catch (e) { return String(e.stderr || e.message); } })()), 'the database refuses pack_override from the shop');
  AS = ADMIN;
  await page.reload(); await page.waitForSelector('tr[data-row]'); await page.waitForTimeout(800);
  ok(/Admin: tap an empty box/.test(await page.textContent('.foot')), 'an admin login sees the admin hint');
  await page.click(`tr[data-row="${r2}"] [data-pass="check"]`); await page.waitForTimeout(500);
  ok(!!(await page.$('#ovr.show')) && /Bed 2|30/.test(await page.textContent('#ovr')), 'an admin tap opens the Sticker Won\'t Scan box');
  await shot('12-admin-override-box.png');
  await page.click('[data-ovrno]'); await page.waitForTimeout(300);
  ok(!(await page.$('#ovr.show')) && sql(`select count(*) from pack_marks where how = 'override'`) === '0', 'Cancel ticks nothing');
  await page.click(`tr[data-row="${r2}"] [data-pass="check"]`); await page.waitForTimeout(400);
  await page.click('[data-ovrgo]'); await page.waitForTimeout(1500);
  ok(/Checked/.test(await toast()), 'Tick It checks the door: ' + await toast());
  ok(sql(`select string_agg(how || ' ' || by_name || ' ' || panel_id, ',') from pack_marks where how = 'override' and state = 'ok'`) === 'override Andrew ' + L(5001, '2')[0], 'kept as an admin override with the admin name and the sticker');
  ok(/Admin Override: Check by Andrew/.test(await page.textContent(`tr[data-row="${r2}"]`)), 'the row says Admin Override: Check by Andrew');
  await shot('13-admin-override-done.png');
  AS = SHOP;
  await page.reload(); await page.waitForSelector('tr[data-row]'); await page.waitForTimeout(800);
  ok(/Admin Override: Check by Andrew/.test(await page.textContent(`tr[data-row="${r2}"]`)), 'the shop sees who overrode it');

  await b.close();
  console.log(fails.length ? '\n' + fails.length + ' FAILED' : '\nall passed');
  process.exit(fails.length ? 1 : 0);
})();
