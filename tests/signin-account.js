// The password reset page asks an administrator for the code first.
//   node tests/signin-account.js
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright'); const fs = require('fs'), path = require('path');
(async () => { const b = await chromium.launch({channel: 'chrome'}), p = await b.newPage(); let put = null, fails = 0;
  const say = (n, ok) => { console.log((ok ? 'PASS ' : 'FAIL ') + n); if(!ok) fails++; };
  for(const code of [true, false]){ put = null; await p.unrouteAll();
    await p.route('**/*', r => { const u = r.request().url(), m = r.request().method(), h = {'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*'}, j = o => r.fulfill({status: 200, headers: h, contentType: 'application/json', body: JSON.stringify(o)});
      if(m === 'OPTIONS') return r.fulfill({status: 204, headers: h});
      if(/account\.html/.test(u)) return r.fulfill({contentType: 'text/html', body: fs.readFileSync(path.join(__dirname, '../dealer-portal/account.html'), 'utf8')});
      if(/auth\/v1\/verify/.test(u)) return j({access_token: 'one', refresh_token: 'x', user: {id: 'u'}});
      if(/signin_state/.test(u)) return j({need: code ? 'code' : null}); if(/challenge/.test(u)) return j({id: 'c'}); if(/factors\/f\/verify/.test(u)) return j({access_token: 'two', refresh_token: 'y'});
      if(/auth\/v1\/user/.test(u)){ if(m === 'PUT'){ put = r.request().headers().authorization; return j({}); } return j({factors: [{id: 'f', status: 'verified', factor_type: 'totp'}]}); }
      return j(/profiles/.test(u) ? [{role: 'admin'}] : {recorded: true}); });
    await p.goto('https://dealers.test/account.html?k=recovery&t=abc'); await p.fill('#p1', 'a long enough one'); await p.fill('#p2', 'a long enough one'); await p.click('#go');
    if(code){ await p.waitForSelector('#gidc-code'); say('the code is asked for first', put === null); await p.fill('#gidc-code', '123456'); await p.click('#gidc-si #go'); }
    await p.waitForSelector('text=You are all set'); say((code ? 'with a code' : 'without a code') + ' the password is saved', put === 'Bearer ' + (code ? 'two' : 'one')); }
  await b.close(); process.exit(fails ? 1 : 0); })();
