// Keyboard only sign in test for Tools 3.122.1 (shop TV has no cursor). Run: node tests/tv-keyboard-signin.js tools-site. Supabase is faked; nothing is sent anywhere.
const { chromium } = require('playwright');
const http = require('http'), fs = require('fs'), path = require('path');
const root = process.argv[2];
const srv = http.createServer((q, r) => {
  let f = path.join(root, decodeURIComponent(q.url.split('?')[0])); if (f.endsWith('/')) f += 'index.html';
  fs.readFile(f, (e, d) => { if (e) { r.writeHead(404); r.end(); } else { r.writeHead(200, {'Content-Type': f.endsWith('.js') ? 'text/javascript' : 'text/html'}); r.end(d); } });
}).listen(8765);
(async () => {
  const b = await chromium.launch(); const p = await b.newPage({viewport:{width:1280,height:720}});
  let sent = null;
  await p.route('https://baakegbtuygtldksmant.supabase.co/**', (rt) => {
    const u = rt.request().url();
    if (u.includes('/auth/v1/token')) { sent = JSON.parse(rt.request().postData()); return rt.fulfill({status:400, contentType:'application/json', body:'{"error_description":"Invalid login credentials"}'}); }
    return rt.fulfill({status:401, body:'{}'});
  });
  await p.goto('http://localhost:8765/board/'); await p.waitForTimeout(800);
  const f = () => p.evaluate(() => document.activeElement && document.activeElement.id);
  console.log('board focus on load:', await f());
  await p.keyboard.type('shoptv'); await p.keyboard.press('Enter'); console.log('after Enter:', await f());
  await p.keyboard.press('ArrowUp'); console.log('ArrowUp:', await f());
  await p.keyboard.press('ArrowDown'); await p.keyboard.type('secret1'); await p.keyboard.press('ArrowDown'); console.log('ArrowDown x2:', await f());
  await p.keyboard.press('Enter'); await p.waitForTimeout(500);
  console.log('sent:', JSON.stringify(sent), 'error:', await p.textContent('#gidc-si-err'), 'focus:', await f());
  await p.screenshot({path:'/tmp/tvt/board-signin.png'});
  sent = null;
  await p.goto('http://localhost:8765/'); await p.waitForTimeout(800);
  console.log('home focus on load:', await f());
  await p.keyboard.type('shoptv'); await p.keyboard.press('Enter'); console.log('home after Enter:', await f());
  await p.keyboard.type('secret1'); await p.keyboard.press('Enter'); await p.waitForTimeout(500);
  console.log('home sent:', JSON.stringify(sent));
  await b.close(); srv.close();
})();
