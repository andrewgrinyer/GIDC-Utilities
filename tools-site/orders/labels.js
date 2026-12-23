/* Andrew 23 Dec: read the printed label on hardware boxes with the camera,
   on the device (no AI), one box or a group of boxes in one photo.
   GidcLabels.group(lines) takes the text lines the reader found (each with
   bbox and confidence) and gathers them into one entry per label: the lines
   that sit together. Each label gives its item number (if it was read) and
   its words; the database decides what it is (hw_pick_labels). A label it
   can't make sense of is passed on as unread, never guessed. */
(function(root){
  var PART = /\bF\s?[CG]?\s?(\d{2,3})\s?([A-Z]{3})\s?(\d{3})\s?([A-Z]{3})?\b/;
  var STYLE = /\b(latitude|dempsey|accent|merano|jazz|longitude|siena|eller|bowery|plymouth|georgian|bell|brookshire|alexandria|andover|whitney|manhattan|northbrook|seville)\b/i;
  var WORDS = /\b(passage|privacy|dummy|combined|rosewood|collins|kinsler|century|alden|camelot|addison|upland|greenwich|matte|black|bronze|nickel|chrome|brass|satin|aged|trim|decorative)\b/ig;
  function fix(t){ /* the reader mixes O/0, I/l/1, S/5 inside item numbers only */
    return t.replace(/\bF\s?C?\s?[0-9OIlS]{2,3}\s?[A-Z]{3}\s?[0-9OIlS]{3}\s?[A-Z]{3}?\b/g, function(m){
      return m.replace(/^(F\s?C?\s?)([0-9OIlS]{2,3})/, function(_, a, b){ return a + b.replace(/O/g, '0').replace(/[Il]/g, '1').replace(/S/g, '5'); })
              .replace(/([A-Z]{3}\s?)([0-9OIlS]{3})/, function(_, a, b){ return a + b.replace(/O/g, '0').replace(/[Il]/g, '1').replace(/S/g, '5'); }); }); }
  function useful(l){
    var t = l.text || '';
    if(PART.test(fix(t))) return true;
    if((l.confidence || 0) < 70) return false;
    var w = t.match(WORDS) || [];
    return STYLE.test(t) || w.length >= 1;
  }
  function group(lines){
    var L = (lines || []).map(function(l){ return {text: String(l.text || '').replace(/\s+/g, ' ').trim(), confidence: l.confidence, b: l.bbox}; })
      .filter(function(l){ return l.text && l.b && useful(l); });
    /* two lines belong to one label when they are close: within about 1.6
       line heights up or down, and side by side or overlapping */
    var p = L.map(function(_, i){ return i; });
    function find(i){ return p[i] === i ? i : (p[i] = find(p[i])); }
    for(var i = 0; i < L.length; i++) for(var j = i + 1; j < L.length; j++){
      var a = L[i].b, b = L[j].b, h = Math.max(a.y1 - a.y0, b.y1 - b.y0, 8);
      var dy = Math.max(0, Math.max(a.y0, b.y0) - Math.min(a.y1, b.y1));
      var dx = Math.max(0, Math.max(a.x0, b.x0) - Math.min(a.x1, b.x1));
      if(dy <= 1.6 * h && dx <= 2.5 * h) p[find(i)] = find(j);
    }
    var G = {};
    L.forEach(function(l, i){ var r = find(i); (G[r] = G[r] || []).push(l); });
    return Object.keys(G).map(function(k){
      var g = G[k].sort(function(a, b){ return a.b.y0 - b.b.y0 || a.b.x0 - b.b.x0; });
      var text = fix(g.map(function(l){ return l.text; }).join(' '));
      var m = PART.exec(text);
      var box = g.reduce(function(o, l){ return {x0: Math.min(o.x0, l.b.x0), y0: Math.min(o.y0, l.b.y0), x1: Math.max(o.x1, l.b.x1), y1: Math.max(o.y1, l.b.y1)}; },
                         {x0: 1e9, y0: 1e9, x1: 0, y1: 0});
      return {mpn: m ? ('F' + (/^F\s?C/.test(m[0]) ? 'C' : '') + m[1] + ' ' + m[2] + m[3] + (m[4] || '')) : null,
              text: text.replace(PART, '').replace(/[^A-Za-z0-9 ,&\/.-]/g, ' ').replace(/\s+/g, ' ').trim(), box: box};
    }).sort(function(a, b){ return a.box.y0 - b.box.y0 || a.box.x0 - b.box.x0; });
  }
  var api = {group: group, PART: PART};
  if(typeof module !== 'undefined' && module.exports) module.exports = api; else root.GidcLabels = api;
})(this);
