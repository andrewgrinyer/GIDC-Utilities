// Face ID, the administrator code and signing in again, on all four sites.
//   node tests/signin.js      (SHOTS=/folder keeps pictures)
// A stand in for Supabase (never the real one) and Chrome's own pretend
// authenticator in place of Face ID.
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright');
const fs = require('fs'), path = require('path'), http = require('http'), crypto = require('crypto');
const ROOT = path.join(__dirname, '..'), PW = 'right-password', SHOTS = process.env.SHOTS;
let fails = 0; const check = (n, ok, got) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got))); if(!ok) fails++; };
const TYPES = {'.js':'text/javascript', '.html':'text/html', '.png':'image/png', '.jpg':'image/jpeg'};
const b64 = o => Buffer.from(JSON.stringify(o)).toString('base64url');
const db = {}; let origin = '';
function reset(role, extra){ Object.assign(db, {role, factors: [], keys: {}, live: {}, n: 0, saves: [], dead: false, down: false, ended: false, noSql: false, dealer: null, calls: []}, extra || {}); }
const USER = {id: '11111111-1111-4111-8111-111111111111', email: 'andrew@example.ca'};
const issue = (aal, method) => { const t = 'r' + (++db.n); db.live[t] = {aal, method}; db.dead = false;
  return {access_token: 'h.' + b64({sub: USER.id, aal, amr: [{method}], n: db.n}) + '.s', refresh_token: t, user: {...USER, factors: db.factors}}; };
const server = http.createServer((q, r) => { let raw = ''; q.on('data', c => raw += c); q.on('end', () => {
  const u = new URL(q.url, 'http://x'), p = decodeURIComponent(u.pathname), body = raw ? (() => { try{ return JSON.parse(raw); }catch(e){ return {}; } })() : {};
  const send = (c, o) => { r.writeHead(c, {'Content-Type': 'application/json'}); r.end(JSON.stringify(o)); };
  const tok = (() => { try{ return JSON.parse(Buffer.from(q.headers.authorization.split('.')[1], 'base64url')); }catch(e){ return null; } })();
  if(!p.startsWith('/auth/') && !p.startsWith('/rest/') && !p.startsWith('/functions/')){
    let f = path.join(ROOT, p.endsWith('/') ? p + 'index.html' : p); if(/^\/(gate|guard|countsheet)\.js$/.test(p)) f = path.join(ROOT, 'tools-site', p);
    if(!fs.existsSync(f) || fs.statSync(f).isDirectory()){ r.writeHead(404); return r.end(); }
    let b = fs.readFileSync(f); if(/\.(html|js)$/.test(f)) b = b.toString().replaceAll('https://baakegbtuygtldksmant.supabase.co', origin);
    r.writeHead(200, {'Content-Type': TYPES[path.extname(f)] || 'text/plain'}); return r.end(b); }
  db.calls.push(q.method + ' ' + p);
  if(p === '/auth/v1/token'){ if(u.searchParams.get('grant_type') === 'password') return body.password === PW ? send(200, issue('aal1', 'password')) : send(400, {error_code: 'invalid_credentials', msg: 'Invalid login credentials'});
    if(db.down) return send(503, {}); const l = db.live[body.refresh_token]; if(!l || db.ended) return send(400, {error_code: 'refresh_token_not_found', msg: 'gone'}); return send(200, issue(l.aal, l.method)); }
  if(p === '/auth/v1/passkeys/authentication/options') return send(200, {challenge_id: 'c1', options: {challenge: crypto.randomBytes(32).toString('base64url'), rpId: 'localhost', userVerification: 'preferred', timeout: 60000}});
  if(p === '/auth/v1/passkeys/authentication/verify'){ const c = body.credential, a = Buffer.from(c.response.authenticatorData, 'base64url');
    if(!db.keys[c.rawId]) return send(400, {error_code: 'webauthn_credential_not_found', msg: 'unknown'}); db.uv = !!(a[32] & 4); db.handle = Buffer.from(c.response.userHandle, 'base64url').toString(); return send(200, issue('aal1', 'passkey')); }
  if(!tok || db.dead) return send(401, {message: 'JWT expired'});
  if(p === '/auth/v1/passkeys/registration/options'){ if(db.factors.length && tok.aal !== 'aal2') return send(403, {error_code: 'insufficient_aal', msg: 'AAL2 needed'});
    return send(200, {challenge_id: 'c2', options: {rp: {name: 'Grinyer', id: 'localhost'}, user: {id: Buffer.from(USER.id).toString('base64url'), name: USER.email, displayName: 'Andrew'}, challenge: crypto.randomBytes(32).toString('base64url'), pubKeyCredParams: [{type: 'public-key', alg: -7}], authenticatorSelection: {residentKey: 'required', userVerification: 'preferred'}}}); }
  if(p === '/auth/v1/passkeys/registration/verify'){ db.keys[body.credential.rawId] = 1; return send(200, {id: 'k1'}); }
  if(p === '/auth/v1/factors'){ db.pending = 'f1'; return send(200, {id: 'f1', type: 'totp', totp: {qr_code: 'data:image/svg+xml;utf-8,<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 9 9"><path fill="#000000" d="M0 0h3v3H0zM6 0h3v3H6zM0 6h3v3H0zM4 4h2v2H4z"/></svg>', secret: 'JBSWY3DPEHPK3PXP', uri: 'otpauth://totp/Grinyer:andrew?secret=JBSWY3DPEHPK3PXP'}}); }
  if(/^\/auth\/v1\/factors\/f1$/.test(p)) return send(200, {});
  if(/challenge$/.test(p)) return send(200, {id: 'ch'});
  if(/factors\/f1\/verify$/.test(p)){ if(body.code !== '123456') return send(422, {error_code: 'mfa_verification_failed', msg: 'Invalid TOTP code entered'}); db.factors = [{id: 'f1', status: 'verified', factor_type: 'totp'}]; return send(200, issue('aal2', 'totp')); }
  if(p === '/auth/v1/user') return send(200, {...USER, factors: db.factors});
  const need = tok.aal === 'aal2' || tok.amr[0].method === 'passkey' ? null : db.factors.length ? 'code' : null;
  if(p === '/rest/v1/rpc/gidc_signin_state') return db.noSql ? send(404, {code: 'PGRST202'}) : send(200, {need, admin: db.role === 'admin', has_code: !!db.factors.length, face_ok: ['manufacturing', 'sanding', 'painting'].indexOf(db.role) < 0});
  if(need) return send(401, {message: 'Your sign in code is needed'});       // what the database does
  if(p === '/rest/v1/profiles') return send(200, [{id: USER.id, name: 'Andrew', role: db.dealer ? null : db.role, dealer_role: db.dealer, dealer_id: db.dealer ? 'd1' : null, active: true, email_verified_at: 'x', measure_tech: true}]);
  if(p === '/rest/v1/dealers') return send(200, [{id: 'd1', slug: 'grinyer', name: 'Grinyer', active: true}]);
  if(q.method !== 'GET') db.saves.push(p);
  send(200, []); }); });

const IPHONE = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1';
const IPAD = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.6 Safari/605.1.15';
const PC = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/142.0.0.0 Safari/537.36';
const MAC = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15';
const SITES = {tools: ['tools-site/', '#si-u', '#si-p', '#si-go', '#grid.show'], measurement: ['measurement-app/', '#si-u', '#si-p', '[data-signin]', '#app:has-text("No jobs yet")'],
  final: ['final-measure/', '#em', '#pw', '[data-signin]', '.v-list'], dealer: ['dealer-portal/', '#si-u', '#si-p', '#si-go', 'text=Sign out']};
(async () => {
  await new Promise(ok => server.listen(0, ok)); origin = 'http://localhost:' + server.address().port;
  let browser; const launch = () => chromium.launch(process.env.CHROME ? {executablePath: process.env.CHROME} : {channel: 'chrome'});
  const open = async (site, ua, w, h) => { const c = await browser.newContext({userAgent: ua || IPHONE, viewport: {width: w || 390, height: h || 844}, deviceScaleFactor: 2, hasTouch: ua === IPAD || !ua, serviceWorkers: 'block'});
    const p = await c.newPage(); p.errs = []; p.on('pageerror', e => p.errs.push(e.message)); p.setDefaultTimeout(9000);
    const cdp = await c.newCDPSession(p); await cdp.send('WebAuthn.enable'); p.va = (await cdp.send('WebAuthn.addVirtualAuthenticator', {options: {protocol: 'ctap2', transport: 'internal', hasResidentKey: true, hasUserVerification: true, isUserVerified: true, automaticPresenceSimulation: true}})).authenticatorId; p.cdp = cdp;
    await p.goto(origin + '/' + SITES[site][0]); return p; };
  const typed = async (p, s, pw) => { await p.fill(SITES[s][1], USER.email); await p.fill(SITES[s][2], pw || PW); await p.click(SITES[s][3]); };
  const shot = async (p, n) => { if(SHOTS) await p.screenshot({path: path.join(SHOTS, n + '.png')}); };
  const signed = p => p.evaluate(() => JSON.parse(localStorage.getItem('gidc:session') || 'null'));
  const sheet = p => p.waitForSelector('#gidc-si h2').then(e => e.textContent());
  for(const s of Object.keys(SITES)){
    try{
      console.log('== ' + s); browser = await launch();
      reset('sales'); let p = await open(s);
      await typed(p, s, 'wrong'); await p.waitForTimeout(400); check('a wrong password stays out', !(await signed(p)));
      await typed(p, s); check('a new iPhone is offered Face ID', await sheet(p) === 'Use Face ID next time?'); if(s === 'tools') await shot(p, '1-offer');
      await p.click('#gidc-si #go'); await p.waitForSelector('#gidc-si', {state: 'detached'}); check('Face ID is saved', Object.keys(db.keys).length === 1);
      check('and they are in', !!(await p.$(SITES[s][4])));
      await p.evaluate(() => localStorage.removeItem('gidc:session')); await p.reload(); await p.waitForSelector('.gidc-face'); await shot(p, '2-signin-' + s);
      await p.click('.gidc-face'); await p.waitForSelector(SITES[s][4]); await p.waitForTimeout(300);
      check('Face ID signs in, no password', !!(await signed(p)) && db.uv && db.handle === USER.id, [db.uv, db.handle]); check('and does not ask again', !(await p.$('#gidc-si')));
      // the pass runs out: renewed quietly
      db.dead = true; const n0 = db.n; await p.reload(); await p.waitForSelector(SITES[s][4]); check('a pass that ran out renews quietly', db.n > n0 && !(await p.$('#gidc-si')));
      // no signal is not signed out
      db.dead = true; db.down = true; await p.evaluate(() => GIDCSignin.renew()); check('a server fault is not a sign out', !!(await signed(p)) && !(await p.$('#gidc-si'))); db.down = false;
      // signed out by the clock, in the middle of something
      db.dead = true; db.ended = true; await p.evaluate(() => { document.body.dataset.mark = 'work'; window.__r = GIDCSignin.renew(); });
      check('signed out: asked on top of the page', await sheet(p) === 'Sign in again'); if(s === 'measurement') await shot(p, '4-again');
      db.ended = false; await p.click('#gidc-si #fc'); await p.waitForSelector('#gidc-si', {state: 'detached'});
      check('the work underneath is still there', await p.evaluate(async () => (await window.__r) === true && document.body.dataset.mark === 'work')); check('no page errors', !p.errs.length, p.errs); await p.context().close();

      // administrator
      reset('admin'); p = await open(s); await typed(p, s);
      check('an administrator is offered the code', await sheet(p) === 'Protect your administrator login'); if(s === 'tools') await shot(p, '3-code-setup');
      await p.fill('#gidc-code', '000000'); await p.click('#gidc-si #go'); await p.waitForFunction(() => /did not match/.test(document.querySelector('#gidc-si .e').textContent)); check('a wrong code is refused', !db.factors.length);
      await p.fill('#gidc-code', '123 456'); await p.click('#gidc-si #go'); await p.waitForFunction(() => /Face ID/.test((document.querySelector('#gidc-si h2') || {}).textContent || ''));
      check('the code is on, then Face ID is offered', db.factors.length === 1); await p.click('#gidc-si #go'); await p.waitForSelector('#gidc-si', {state: 'detached'}); check('Face ID after the code works', Object.keys(db.keys).length === 1);
      await p.evaluate(() => localStorage.removeItem('gidc:session')); await p.reload(); await p.waitForSelector(SITES[s][1]); await typed(p, s);
      check('next time the password is not enough', await sheet(p) === 'Enter your code' && !(await signed(p))); if(s === 'tools') await shot(p, '5-code');
      await p.click('#gidc-si #no'); await p.waitForTimeout(300); check('cancelling stays out', !(await signed(p)));
      await typed(p, s); await sheet(p); await p.fill('#gidc-code', '123456'); await p.press('#gidc-code', 'Enter'); await p.waitForSelector(SITES[s][4]); check('password and code gets in', !!(await signed(p)));
      // an old password only sign in, once a code exists
      const old = issue('aal1', 'password'); await p.evaluate(o => localStorage.setItem('gidc:session', JSON.stringify(o)), old); await p.reload();
      check('an older sign in elsewhere is asked for the code', await sheet(p) === 'Enter your code'); await p.fill('#gidc-code', '123456'); await p.click('#gidc-si #go'); await p.waitForSelector(SITES[s][4]);
      check('no page errors (administrator)', !p.errs.length, p.errs); await p.context().close();

      // an administrator's own computer, and nobody else's
      for(const [ua, name] of [[PC, 'Windows Hello'], [MAC, 'Touch ID']]){
        reset('admin', {factors: [{id: 'f1', status: 'verified', factor_type: 'totp'}]}); p = await open(s, ua, 1280, 800); await p.waitForTimeout(250);
        check(name + ': no button before it is set up', !(await p.$('.gidc-face'))); await typed(p, s); await sheet(p); await p.fill('#gidc-code', '123456'); await p.click('#gidc-si #go');
        await p.waitForFunction(n => ((document.querySelector('#gidc-si h2') || {}).textContent || '') === 'Use ' + n + ' next time?', name); check(name + ': an administrator is offered it', true);
        if(s === 'tools' && ua === PC) await shot(p, '6-pc-offer'); await p.click('#gidc-si #go'); await p.waitForSelector('#gidc-si', {state: 'detached'});
        await p.evaluate(() => localStorage.removeItem('gidc:session')); await p.reload(); await p.waitForSelector('.gidc-face'); if(s === 'tools' && ua === PC) await shot(p, '7-pc-signin');
        check(name + ': the button says so', await p.textContent('.gidc-face') === 'Sign in with ' + name); await p.click('.gidc-face'); await p.waitForSelector(SITES[s][4]); await p.waitForTimeout(200);
        check(name + ': in with no phone and no code', !!(await signed(p)) && !(await p.$('#gidc-si')) && db.uv); check(name + ': no page errors', !p.errs.length, p.errs); await p.context().close(); }
      reset('sales'); p = await open(s, PC, 1280, 800); await typed(p, s); await p.waitForSelector(SITES[s][4]); await p.waitForTimeout(400); check('sales on a computer: nothing offered', !(await p.$('#gidc-si')) && !!(await signed(p))); await p.context().close();

      // iPad, and before the SQL is in
      reset(s === 'tools' ? 'manufacturing' : 'sales'); p = await open(s, IPAD, 1024, 768); await p.waitForTimeout(300); check('no Face ID button on an iPad', !(await p.$('.gidc-face')));
      await typed(p, s); await p.waitForSelector(SITES[s][4]); await p.waitForTimeout(300); check('an iPad signs in as it always did', !(await p.$('#gidc-si')) && !!(await signed(p))); await p.context().close();
      reset('admin', {factors: [{id: 'f1', status: 'verified', factor_type: 'totp'}]}); p = await open(s, IPAD, 1024, 768); await typed(p, s); await sheet(p); await p.fill('#gidc-code', '123456'); await p.click('#gidc-si #go'); await p.waitForSelector(SITES[s][4]); await p.waitForTimeout(400); check('an administrator on an iPad gives the code and is not offered a passkey', !(await p.$('#gidc-si')) && !!(await signed(p))); await p.context().close();
      reset('admin', {noSql: true}); p = await open(s, IPAD, 1024, 768); await typed(p, s); await p.waitForSelector(SITES[s][4]); await p.waitForTimeout(200); check('works before the SQL is installed', !(await p.$('#gidc-si'))); await p.context().close();
    }catch(e){ check(s + ' ran to the end', false, e.message.slice(0, 500)); }
    await browser.close();
  }
  console.log('== production TV'); browser = await launch();
  try{
    const FIRE = 'Mozilla/5.0 (Linux; Android 9; AFTMM) AppleWebKit/537.36 (KHTML, like Gecko) Silk/120.4.1 like Chrome/120.0.6099.230 Safari/537.36';
    reset('tv'); let p = await open('tools', FIRE, 1920, 1080); check('no Face ID on the TV', !(await p.$('.gidc-face'))); await p.fill('#si-u', 'tv'); await p.fill('#si-p', PW); await p.click('#si-go');
    await p.waitForURL('**/tools-site/board/'); await p.waitForTimeout(700); check('signing in goes straight to the board', !(await p.$('#gidc-hold')) && !(await p.$('#gidc-si')));
    check('the board asks for its own data', db.calls.some(c => /production_board_state/.test(c)), db.calls.slice(-6));
    await p.goto(origin + '/tools-site/dashboard/'); await p.waitForTimeout(500); check('another tool turns it away', /Not one of yours/.test(await p.textContent('body')));
    await p.goto(origin + '/tools-site/'); await p.waitForURL('**/tools-site/board/'); check('the tools page sends it back to the board', true); await p.context().close();
    for(const role of ['installer', 'sales']){ reset(role); p = await open('tools', PC, 1280, 800); await typed(p, 'tools'); await p.waitForSelector('#grid.show'); check(role + ' still has the board tile', /Production Board/.test(await p.textContent('#grid'))); await p.context().close(); }
    reset('admin'); p = await open('tools', IPAD, 1024, 900); await typed(p, 'tools'); await p.waitForSelector('#gidc-si #no'); await p.click('#gidc-si #no'); await p.click('#si-people'); await p.waitForTimeout(600);
    check('People offers Production TV', /Production TV/.test(await p.innerHTML('#people'))); await p.context().close();
  }catch(e){ check('production TV ran to the end', false, e.message.slice(0, 400)); }
  await browser.close();
  server.close(); console.log(fails ? fails + ' FAILED' : 'ALL PASSED'); process.exit(fails ? 1 : 0);
})();
