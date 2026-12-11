const { chromium } = require('playwright');
const fs = require('fs');
(async () => {
  const b = await chromium.launch(); const p = await b.newPage();
  await p.route('**/*', r => r.request().url().startsWith('file:') ? r.continue() : r.abort());
  p.on('pageerror', e => {});
  await p.goto('file:///home/user/gidc-utilities/dealer-portal/index.html');
  await p.waitForTimeout(1500);
  const orders = JSON.parse(fs.readFileSync('portal.json'));
  const res = await p.evaluate((orders) => {
    const out = [];
    const { unzipSync } = fflate;
    const zip = unzipSync(templateBytes());
    for (const o of orders) {
      const order = asBuilt({ id:o.id, customer_name:"X", form:{ rows:o.rows } });
      let cap = {};
      const keep = setCell;
      setCell = (xml, ref, v) => { cap[ref] = v; return xml; };
      try { fillUploadDb("", order, zip); } catch(e) { out.push({oid:o.oid, err:String(e)}); setCell = keep; continue; }
      setCell = keep;
      const rows = (order.form.rows||[]).slice(0, PAGE_ROWS.length);
      rows.forEach((r,i) => {
        const row = 37+i, f = {};
        for (const c of ["B","C","D","E","F","I","J","K","L","M","N","O","P","Q","R","S","T","U","W","X","Y","Z","AF"]) f[c] = cap[c+row];
        let pc = null; try { pc = panelCut(r); } catch(e) {}
        out.push({oid:o.oid, f, leaves:leafCount(r), doorType:r.doorType, opening:r.opening, width:r.width, height:r.height, minW:r.minW, minH:r.minH, pc});
      });
    }
    return out;
  }, orders);
  fs.writeFileSync('portal-calc.json', JSON.stringify(res));
  console.log(res.length, res.filter(x=>x.err).length, JSON.stringify(res[0]));
  await b.close();
})();
