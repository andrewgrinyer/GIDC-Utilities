/* countsheet.js: the count sheet on every material tracker.

   Andrew, 30 November: "an option to each of the material trackers to
   print a count sheet that I can give to the employees to do an on hand
   count of the materials. We should make the formatting clear enough
   that I can take a photo of the hand written counts and upload it here
   to entry."

   Print count sheet, on each tracker: every item on the list, one row
   each, with a row number, a short code, the name and unit, and a big
   empty box for the count. Who counted and the day go at the top of every
   page, and black squares mark the corners, so a phone photo of the
   filled sheet reads cleanly. No stock figures are printed, so the count
   is a real count, not a copy. (Andrew, 30 November: no reading of the
   photo in the tools site; the photo comes to Claude.)

   A tracker hands over what it lists:

     GIDCCountSheet.attach({
       list:    'Shop Supplies',         the sheet title
       prefix:  'SHP',                   printed beside the title
       buttons: element,                 where the button goes
       items:   function(){ return [{key, name, sub, unit, group}] },
       unitNote: optional line printed under the instructions
     });

   The short code is worked out from the item's own id, so a row can be
   told apart even if two items have similar names. Paper is US Letter, portrait, 13 rows a page. */
(function(){
'use strict';

var BUDGET = 8.1, BLANKS = 4;   // inches of rows on a page
var CODE_CHARS = 'ACDEFHJKLMNPRTUVWXY34679';   // nothing that reads as another letter or number

function esc(s){
  return String(s == null ? '' : s).replace(/[&<>"]/g, function(c){
    return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]; });
}
function iso(d){
  return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0');
}
var MONTHS = ['January','February','March','April','May','June','July','August','September','October','November','December'];
function longDay(s){ var p = String(s).split('-').map(Number); return MONTHS[p[1] - 1] + ' ' + p[2] + ', ' + p[0]; }

/* A short code from the item's id: the same id always gives the same
   code. Two items that land on the same three letters: the later one in
   the list gets a fourth. */
function hash(s){
  var h = 2166136261;
  for(var i = 0; i < s.length; i++){ h ^= s.charCodeAt(i); h = Math.imul(h, 16777619) >>> 0; }
  return h >>> 0;
}
function codeFor(key, len){
  var h = hash(String(key)), out = '';
  for(var i = 0; i < len; i++){ out += CODE_CHARS[h % CODE_CHARS.length]; h = Math.floor(h / CODE_CHARS.length) || hash(out + key); }
  return out;
}
function withCodes(items){
  var seen = {};
  return items.map(function(it, i){
    var c = codeFor(it.key, 3);
    if(seen[c]) c = codeFor(it.key, 4);
    seen[c] = 1;
    return {key: it.key, name: it.name, sub: it.sub || '', unit: it.unit || '', group: it.group || '', code: c, row: i + 1};
  });
}

/* ---- the look -------------------------------------------------------------- */
var STYLE = [
'#cs-shade{position:fixed;inset:0;z-index:900;background:rgba(20,20,24,.55);overflow:auto;-webkit-overflow-scrolling:touch;padding:14px 10px 40px}',
'#cs-shade .cs-bar{position:sticky;top:0;z-index:2;display:flex;gap:8px;flex-wrap:wrap;align-items:center;max-width:820px;margin:0 auto 12px;',
'  background:#fff;border-radius:12px;padding:10px 12px;box-shadow:0 2px 12px rgba(0,0,0,.18);font:15px/1.4 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif;color:#17171A}',
'#cs-shade .cs-bar b{font-size:16px}',
'#cs-shade .cs-bar .sp{flex:1}',
'#cs-shade button.cs-go{border:0;border-radius:9px;background:#C80000;color:#fff;font:600 14px/1 inherit;padding:10px 16px;min-height:38px;cursor:pointer}',
'#cs-shade button.cs-go:disabled{opacity:.5;cursor:default}',
'#cs-shade button.cs-plain{border:1px solid #E2E2E6;background:#fff;color:#17171A;border-radius:9px;font:600 14px/1 inherit;padding:9px 13px;min-height:38px;cursor:pointer}',
'#cs-sheet .cs-page{background:#fff;color:#000;width:8.5in;min-height:11in;margin:0 auto 14px;padding:.45in .5in .4in;position:relative;box-sizing:border-box;',
'  font:13px/1.3 Arial,Helvetica,sans-serif;box-shadow:0 2px 14px rgba(0,0,0,.25)}',
'@media (max-width:860px){#cs-sheet .cs-page{transform-origin:top left}}',
'.cs-page .cs-mark{position:absolute;width:.22in;height:.22in;background:#000}',
'.cs-page .tl{top:.18in;left:.18in}.cs-page .tr{top:.18in;right:.18in}.cs-page .bl{bottom:.18in;left:.18in}.cs-page .br{bottom:.18in;right:.18in}',
'.cs-head{display:flex;align-items:flex-end;gap:12px;border-bottom:3px solid #000;padding-bottom:6px}',
'.cs-head h1{font-size:25px;margin:0;line-height:1.05;letter-spacing:.01em}',
'.cs-head .cs-kind{font-size:12px;font-weight:700;letter-spacing:.12em;text-transform:uppercase}',
'.cs-head .cs-pg{margin-left:auto;text-align:right;font-size:15px;font-weight:700;white-space:nowrap}',
'.cs-head .cs-pg small{display:block;font-size:11px;font-weight:400}',
'.cs-who{display:flex;gap:18px;margin:12px 0 6px;font-size:15px;font-weight:700}',
'.cs-who div{flex:1;display:flex;align-items:flex-end;gap:8px;white-space:nowrap}',
'.cs-who span{flex:1;border-bottom:2px solid #000;height:24px}',
'.cs-how{font-size:12px;margin:4px 0 8px}',
'table.cs-t{width:100%;border-collapse:collapse;table-layout:fixed}',
'.cs-t th{font-size:11px;text-transform:uppercase;letter-spacing:.06em;text-align:left;padding:3px 6px;border-bottom:2px solid #000}',
'.cs-t td{border-bottom:1px solid #000;padding:0 6px;height:.6in;box-sizing:border-box;vertical-align:middle}',
'.cs-t td.n{font-size:20px;font-weight:700;text-align:right;padding-right:10px}',
'.cs-t td.c{font:700 15px/1 "Courier New",Courier,monospace;letter-spacing:.08em}',
'.cs-t td.i b{display:block;font-size:15px;line-height:1.15;overflow:hidden;max-height:2.3em}',
'.cs-t td.i small{display:block;font-size:11px;color:#222;overflow:hidden;white-space:nowrap;text-overflow:ellipsis}',
'.cs-t td.u{font-size:13px}',
'.cs-t td.b{padding:0 6px}',
'.cs-t td.b div{height:.48in;box-sizing:border-box;border:3px solid #000;border-radius:3px}',
'.cs-t tr.g td{height:.34in;box-sizing:border-box;padding:8px 6px 3px;font-size:12px;font-weight:700;letter-spacing:.1em;text-transform:uppercase;border-bottom:2px solid #000}',
'.cs-t tr.x td.i{border-bottom:1px solid #000}',
'.cs-t tr.x td.i div{border-bottom:1px dotted #000;height:.3in}',
'.cs-foot{position:absolute;left:.5in;right:.5in;bottom:.3in;font-size:10.5px;display:flex;justify-content:space-between}',
'#cs-sheet{display:block}',
/* a short note in the same frame */
'#cs-box{max-width:820px;margin:0 auto;background:#fff;border-radius:12px;padding:14px 16px 18px;color:#17171A;font:15px/1.45 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif}',
'#cs-box p{margin:6px 0}',
'#cs-box .cs-acts{display:flex;gap:8px;flex-wrap:wrap;align-items:center;margin-top:14px}',
'@media print{',
'  @page{size:letter portrait;margin:0}',
'  html.cs-printing body{background:#fff !important;padding:0 !important;margin:0 !important}',
'  html.cs-printing body > *:not(#cs-shade){display:none !important}',
'  html.cs-printing #cs-shade{position:static;background:none;padding:0;overflow:visible}',
'  html.cs-printing #cs-shade .cs-bar{display:none !important}',
'  html.cs-printing #cs-sheet .cs-page{margin:0;box-shadow:none;transform:none !important;height:11in;overflow:hidden;page-break-after:always;break-after:page}',
'  html.cs-printing #cs-sheet .cs-page:last-child{page-break-after:auto;break-after:auto}',
'  html.cs-printing #cs-sheet .cs-mark{-webkit-print-color-adjust:exact;print-color-adjust:exact}',
'}'
].join('\n');
function addCss(){
  if(document.getElementById('cs-css')) return;
  var s = document.createElement('style'); s.id = 'cs-css'; s.textContent = STYLE;
  document.head.appendChild(s);
}

/* ---- the sheet ---------------------------------------------------------------- */
function rowsHtml(rows){
  return rows.map(function(r){
    if(r.groupHead) return '<tr class="g"><td colspan="5">' + esc(r.groupHead) + '</td></tr>';
    if(r.blank) return '<tr class="x"><td class="n"></td><td class="c"></td><td class="i" colspan="2"><div></div></td><td class="b"><div></div></td></tr>';
    return '<tr><td class="n">' + r.row + '</td><td class="c">' + esc(r.code) + '</td>' +
      '<td class="i"><b>' + esc(r.name) + '</b>' + (r.sub ? '<small>' + esc(r.sub) + '</small>' : '') + '</td>' +
      '<td class="u">' + esc(r.unit) + '</td><td class="b"><div></div></td></tr>';
  }).join('');
}
function sheetHtml(o, items){
  var printed = iso(new Date());
  /* lay the rows out on pages; a group heading takes the place of a row
     and is never left alone at the foot of a page */
  var flow = [], lastGroup = null;
  items.forEach(function(it){
    if(it.group && it.group !== lastGroup){ flow.push({groupHead: it.group}); }
    lastGroup = it.group;
    flow.push(it);
  });
  /* rows are 0.6 in high and a heading about 0.34 in; a page has room
     for 8.1 in of them under its heading */
  function height(list){ return list.reduce(function(t, r){ return t + (r.groupHead ? 0.34 : 0.6); }, 0); }
  var pages = [], cur = [];
  flow.forEach(function(r){
    var need = r.groupHead ? 0.34 + 0.6 : 0.6;     // a heading never ends a page
    if(cur.length && height(cur) + need > BUDGET){ pages.push(cur); cur = []; }
    cur.push(r);
  });
  /* the blank rows for anything found that is not on the list */
  var blanks = [{groupHead: 'Found but not on this list: write what it is and how many'}];
  for(var b = 0; b < BLANKS; b++) blanks.push({blank: true});
  if(cur.length && height(cur) + height(blanks) > BUDGET){ pages.push(cur); cur = []; }
  cur = cur.concat(blanks); pages.push(cur);

  var total = pages.length;
  return pages.map(function(rows, p){
    return '<div class="cs-page">' +
      '<i class="cs-mark tl"></i><i class="cs-mark tr"></i><i class="cs-mark bl"></i><i class="cs-mark br"></i>' +
      '<div class="cs-head"><div><div class="cs-kind">Grinyer on hand count &middot; ' + esc(o.prefix || '') + '</div>' +
        '<h1>' + esc(o.list) + '</h1></div>' +
        '<div class="cs-pg">Page ' + (p + 1) + ' of ' + total + '<small>Printed ' + esc(longDay(printed)) + '</small></div></div>' +
      '<div class="cs-who"><div>Counted by <span></span></div><div>Date counted <span></span></div></div>' +
      '<div class="cs-how">Count what is on the shelf and write the number in the box, one number per box, ' +
        'clear and large. Write <b>0</b> when there are none. Leave the box empty only if you did not count it. ' +
        'Part of a unit as a decimal: half is <b>.5</b>.' + (o.unitNote ? ' ' + esc(o.unitNote) : '') + '</div>' +
      '<table class="cs-t"><colgroup><col style="width:.5in"><col style="width:.75in"><col><col style="width:1in"><col style="width:1.45in"></colgroup>' +
        '<thead><tr><th style="text-align:right">#</th><th>Code</th><th>Item</th><th>Unit</th><th>Count on hand</th></tr></thead>' +
        '<tbody>' + rowsHtml(rows) + '</tbody></table>' +
      '<div class="cs-foot"><span>' + esc(o.list) + ', page ' + (p + 1) + ' of ' + total + '</span>' +
        '<span>Back to the office when done. Photo the whole page, flat, all four black squares in view.</span></div>' +
    '</div>';
  }).join('');
}

function shade(){
  var s = document.getElementById('cs-shade');
  if(!s){ s = document.createElement('div'); s.id = 'cs-shade'; document.body.appendChild(s); }
  document.documentElement.style.overflow = 'hidden';
  return s;
}
function closeShade(){
  var s = document.getElementById('cs-shade');
  if(s) s.parentNode.removeChild(s);
  document.documentElement.style.overflow = '';
  document.documentElement.classList.remove('cs-printing');
}
/* On a phone the letter sized pages are scaled down to fit the screen;
   printing puts them back to full size. */
function fitPages(){
  var w = Math.min(window.innerWidth - 20, 816);
  var k = w / 816;
  Array.prototype.forEach.call(document.querySelectorAll('#cs-sheet .cs-page'), function(pg){
    pg.style.transform = k < 1 ? 'scale(' + k + ')' : '';
    pg.style.marginBottom = k < 1 ? (14 - 1056 * (1 - k)) + 'px' : '';
  });
}

function printSheet(o){
  var items = withCodes(o.items());
  if(!items.length){ alertBox('There is nothing on this list to count yet.'); return; }
  var s = shade();
  s.innerHTML = '<div class="cs-bar"><b>Count sheet: ' + esc(o.list) + '</b><span>' + items.length + ' items</span><span class="sp"></span>' +
    '<button class="cs-go" id="cs-print">Print</button><button class="cs-plain" id="cs-close">Close</button></div>' +
    '<div id="cs-sheet">' + sheetHtml(o, items) + '</div>';
  fitPages();
  document.getElementById('cs-close').onclick = closeShade;
  document.getElementById('cs-print').onclick = function(){
    document.documentElement.classList.add('cs-printing');
    Array.prototype.forEach.call(document.querySelectorAll('#cs-sheet .cs-page'), function(pg){ pg.style.transform = ''; pg.style.marginBottom = ''; });
    setTimeout(function(){ window.print(); }, 50);
  };
}
window.addEventListener('afterprint', function(){
  if(!document.documentElement.classList.contains('cs-printing')) return;
  document.documentElement.classList.remove('cs-printing');
  fitPages();
});
window.addEventListener('resize', function(){ if(!document.documentElement.classList.contains('cs-printing')) fitPages(); });

function alertBox(text){
  var s = shade();
  s.innerHTML = '<div id="cs-box"><p>' + esc(text) + '</p><div class="cs-acts"><button class="cs-plain" id="cs-close">Close</button></div></div>';
  document.getElementById('cs-close').onclick = closeShade;
}

/* ---- the buttons ------------------------------------------------------------------ */
function attach(o){
  addCss();
  var wrap = o.buttons;
  if(!wrap) return;
  var p = document.createElement('button');
  p.type = 'button'; p.className = o.buttonClass || 'plain small'; p.textContent = 'Print count sheet';
  p.title = 'A sheet listing every item with a box for the count, to hand out for an on hand count';
  p.onclick = function(){ printSheet(o); };
  wrap.appendChild(p);
}

window.GIDCCountSheet = {attach: attach};
})();
