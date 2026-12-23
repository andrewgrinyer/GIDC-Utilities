// Phase 3 (Andrew, 9 and 10 Dec 2026): a Proliner preset file made from the
// sold contract on a dealer portal order, so the tech does not type every
// opening into the Proliner by hand.
//
// TEST ONLY for now: Andrew loads the files this makes into the Proliner to
// see whether it takes them. The button on the portal order comes after.
//
// The format copies the Proliner's own export exactly (sample: EYRE 2662,
// "GIDC Options 5.0"), with one Measurement per swing door and no
// MeasurementData, because that is what the Proliner measures at the house.
// What we know from the sample: Measurement Name is the door number, Style
// holds the location, Interior is a single door, InteriorDouble a pair.
//
// Two libraries (Andrew, 10 Dec): "GIDC Options 5.0" is the normal one, and
// the stock ProlinerDoorLibrary (tests/fixtures/ProlinerDoorLibrary.xml) is
// the one tested on 10 Dec. In the stock library Location is its own field
// (as the custom fields sit at the end of a measurement in the GIDC export),
// Style is the door kind (HC, SC, FD, PK, BF, BP), and the hinge and lock
// names differ (3.5_R0.6250, Standard_lock).
//
//   node scripts/proliner-preset.js order.json > preset.xml       (a portal order's form, GIDC Options 5.0)
//   node scripts/proliner-preset.js --lib stock order.json > preset.xml   (the stock ProlinerDoorLibrary)
//   node scripts/proliner-preset.js --strip export.xml > preset.xml (a real export, measurements taken out)
const fs = require('fs');

/* PROLINER STOCK START: plain browser code, copied into the Final Measure app by
   scripts/port-proliner.js. No Node in here. */
const x = v => String(v == null ? '' : v).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const isSwing = r => /swing|pre[\s-]*hung/i.test(r.doorType || '');
/* Andrew 10 Dec: only single and double swing doors go into the Proliner file.
   Pre hung doors do not (a Pre-Hung type, or a swing sold on a Rough Opening). */
const inFile = r => /swing/i.test(r.doorType || '') && !/pre[\s-]*hung/i.test(r.doorType || '') &&
  !(((r.sold || {}).cond || r.cond) === 'Rough Opening');
const isDouble = r => /double/i.test(r.doorType || '');
/* Final Measure 1.29.1, Andrew 19 Dec: door thickness from the product type
   (1.75 thick ones 1.750, every other 1.375), unless picked on Final Measure */
const thickOfType = r => (/1\.75|1 3\/4/.test(r.productType || '') ? '1.750' : '1.375');
const thick = r => { const t = (r.final || {}).thick; return t === '1.375' || t === '1.750' ? t : thickOfType(r); };
// our swing code is hand then way, LI = Left In; the sample pairs Handing with SwingDirection
function swingOf(r){
  const s = String((r.final && r.final.swing) || r.swing || (r.sold && r.sold.swing) || '').toUpperCase();
  return {hand: s[0] === 'L' ? 'Left' : s[0] === 'R' ? 'Right' : '', way: s[1] === 'I' ? 'Inside' : s[1] === 'O' ? 'Outside' : ''};
}

// "3.5 Inch 0.625 R" in our lists is "3.5_R0.6250" in the stock library
const stockHinge = (t, dflt) => { const m = /([\d.]+)\s*Inch\s*([\d.]+)\s*R/i.exec(t || '');
  return m ? (+m[1]).toFixed(1) + '_R' + (+m[2]).toFixed(4) : (dflt || '3.0_R0.6250'); };
/* Andrew's upload standards, 10 Dec: floor reveal 0.5, hinges 3.0_R0.2500 (unless a hinge was
   picked for the door), hinge backset 0.2500, project named LASTNAME + the street number digits */
const STOCK_HINGE = '3.0_R0.2500';
/* Final Measure 1.6, Andrew 10 Dec: the tech picks hinge size and radius,
   hinge backset and the handle (lock) at the house from the library's own
   lists; reveal 0.0938 all round on the stock library (0.094 would not load; GIDC Options 5.0 keeps 0.094, Andrew 14 Dec), floor 0.5, measured from Carpet. */
const STOCK_HINGE_SIZES = ['3.0', '3.5', '4.0', '4.5'], STOCK_HINGE_RADII = ['0.2500', '0.6250'];
const STOCK_BACKSETS = ['0.1563', '0.1875', '0.2188', '0.2500', '0.2813', '0.3125'], STOCK_BACKSET = '0.2500';
const STOCK_LOCKS = ['Standard_lock', 'None'], STOCK_LOCK = 'Standard_lock';
// Final Measure 1.9, Andrew 10 Dec: the astragal on a double is picked from the library, 0 unless picked
const STOCK_ASTRAGALS = ['0.0000', '0.2500', '0.3750', '0.5000'];
// Final Measure 1.15, Andrew 14 Dec: the floor reveal (gap under the door) is a quick pick
// per door, 0.5 (his standard) unless picked. The values are a guess, asked Andrew.
const FLOOR_REVEALS = ['0.2500', '0.3750', '0.5000', '0.6250', '0.7500', '1.0000'], FLOOR_REVEAL = '0.5000';
const floorRevealOf = r => { const v = (r.final && r.final.floorReveal) || ''; return v !== '' && FLOOR_REVEALS.some(k => +k === +v) ? (+v).toFixed(4) : FLOOR_REVEAL; };
const astragalOf = (r, list) => { const a = (r.final && r.final.astragal) || ''; return list.some(v => +v === +a) && a !== '' ? (+a).toFixed(4) : '0.0000'; };
const stockBackset = r => { const b = (r.final && r.final.hBackset) || ''; return STOCK_BACKSETS.indexOf(b) >= 0 ? b : STOCK_BACKSET; };
const stockLock = r => { const l = (r.final && r.final.lock) || ''; return STOCK_LOCKS.indexOf(l) >= 0 ? l : STOCK_LOCK; };
const stockName = o => {
  const last = String(o.order_ref || '').trim().split(/\s+/).pop() || 'ORDER';
  const digits = (String(o.customer_addr || '').match(/\d+/) || [''])[0];
  return (last.toUpperCase() + ' ' + digits).trim();
};
// the stock library's Style: HC hollow core, SC solid core (FD, PK, BF, BP not used for swing doors here)
const stockStyle = r => /solid/i.test(r.productType || '') ? 'SC' : 'HC';

/* The stock ProlinerDoorLibrary, written EXACTLY as the Proliner's own export
   from that library (tests/fixtures/proliner-stock-export.xml, leboyeReo1492,
   Andrew 10 Dec): two space indent, no DateTime on the project, no project
   fields at the end, hinge and lock children in its order, an EMPTY lock
   backset (2.375 and 0.2188 were both refused as "unknown backset"), the
   blank door inside the door and again as a measurement field. The settings
   the tech sets at the house (tolerances, floor) are the export's. */
function stockSize(r){
  const f = r.final || {}, so = r.sold || {};   // a slab width or door height changed at the final measure wins
  const w = +(f.slabW || so.slabW || r.slabW || 0), h = +(f.doorH || so.slabH || r.slabH || 0);
  return w > 0 && h > 0 ? {name: w + 'x' + h, w: w.toFixed(4), h: h.toFixed(4)} : null;
}
function stockMeasurement(r){
  const dbl = isDouble(r), sw = swingOf(r), tag = dbl ? 'InteriorDouble' : 'Interior', I = n => '  '.repeat(n);
  const hand = sw.hand || 'Right', side = hand === 'Right' ? 'Left' : 'Right';   // the export, Proliner Outside: hinges opposite the handing
  const hinges = (r.final && r.final.hQty) || r.hQty || 2, hType = stockHinge((r.final && r.final.hSize) || r.hSize || '', STOCK_HINGE);
  const z = stockSize(r), lock = stockLock(r);
  const blank = t => z ? I(5) + '<BlankDoor Name="' + z.name + '" Type="' + t + '" Width="' + z.w + '" Height="' + z.h + '"/>\n' : '';
  return I(3) + '<Measurement Name="' + x(r.opening) + '">\n' +
    I(4) + '<CornerPoints>No</CornerPoints>\n' +
    I(4) + '<' + tag + '>\n' +
    I(5) + '<TemplateName></TemplateName>\n' +
    I(5) + '<OpeningTolerance Approved="Yes">0.5000</OpeningTolerance>\n' +
    I(5) + '<OpeningBottomTolerance>1.0000</OpeningBottomTolerance>\n' +
    I(5) + '<OpeningTopTolerance>0.5000</OpeningTopTolerance>\n' +
    I(5) + (dbl ? '<DoorTolerance ActiveApproved="Yes" PassiveApproved="Yes">1.0000</DoorTolerance>\n' : '<DoorTolerance Approved="Yes">1.0000</DoorTolerance>\n') +
    I(5) + '<DoorBottomTolerance>1.0000</DoorBottomTolerance>\n' +
    I(5) + '<DoorTopTolerance>1.0000</DoorTopTolerance>\n' +
    I(5) + '<ProlinerPosition>Outside</ProlinerPosition>\n' +
    I(5) + '<SwingDirection>' + (sw.way || 'Inside') + '</SwingDirection>\n' +
    I(5) + '<Handing>' + hand + '</Handing>\n' +
    I(5) + '<Style>' + stockStyle(r) + '</Style>\n' +
    I(5) + '<Thickness>' + thick(r) + '</Thickness>\n' +
    I(5) + '<Reveal>0.0938</Reveal>\n' + I(5) + '<TopReveal>0.0938</TopReveal>\n' +
    I(5) + '<FloorReveal>' + floorRevealOf(r) + '</FloorReveal>\n' + I(5) + '<FloorOffset>0.0000</FloorOffset>\n' +
    I(5) + '<FloorReference>Carpet</FloorReference>\n' +
    I(5) + '<Hinges>\n' + I(6) + '<Measure>Yes</Measure>\n' + (dbl ? '' : I(6) + '<Side>' + side + '</Side>\n') +
      I(6) + '<Quantity>' + x(hinges) + '</Quantity>\n' + I(6) + '<Backset>' + stockBackset(r) + '</Backset>\n' +
      I(6) + '<Type>' + hType + '</Type>\n' + I(5) + '</Hinges>\n' +
    // the Proliner refuses a lock Measure on a double ("Cannot have lock Measure element for double opening type", 10 Dec)
    // None: no handle to place (Measure No, Quantity 0; not tried on the Proliner yet)
    I(5) + '<Locks>\n' + (dbl ? '' : I(6) + '<Measure>' + (lock === 'None' ? 'No' : 'Yes') + '</Measure>\n') +
      I(6) + '<Quantity>' + (lock === 'None' ? 0 : 1) + '</Quantity>\n' +
      // its export writes an empty lock Backset, but its upload refuses it ("unknown element Backset", 10 Dec)
      I(6) + '<Type>' + lock + '</Type>\n' +
      // no PassiveType and (below) no SwingType: this library has no passive handle and the upload refused it (10 Dec)
      I(5) + '</Locks>\n' +
    (dbl ? I(5) + '<ActiveSide>' + hand + '</ActiveSide>\n' + I(5) + '<Type>Symmetrical</Type>\n' +
           I(5) + '<Split>0.0000</Split>\n' + I(5) + '<Astragal>' + astragalOf(r, STOCK_ASTRAGALS) + '</Astragal>\n' : '') +
    blank('Active') + (dbl ? blank('Passive') : '') +
    I(4) + '</' + tag + '>\n' +
    I(4) + '<Location>' + x(r.location || '') + '</Location>\n' +
    I(4) + '<ProductionProfile>Production1</ProductionProfile>\n' +
    // Andrew 10 Dec: the stock library takes one WxH, doubles too (GIDC Options 5.0 takes WxH WxH)
    I(4) + '<BlankDoor>' + (z ? z.name : '') + '</BlankDoor>\n' +
    I(3) + '</Measurement>\n';
}
function stockPreset(o, only, name){
  const rows = ((o.form && o.form.rows) || []).filter(inFile).filter(r => !only || only(r));
  return '<?xml version="1.0" encoding="UTF-8"?>\n<ProlinerDoor Version="1.0" Unit="inch">\n' +
    '  <Project Name="' + x(name || stockName(o)) + '">\n' +
    '    <Measurements>\n' + rows.map(stockMeasurement).join('') + '    </Measurements>\n' +
    '  </Project>\n</ProlinerDoor>\n';
}

/* GIDC Options 5.0 (tests/fixtures/GIDC-Door-Options-5.0.xml, "GIDC Door
   Options 5.0 Revised April 20 2026", Andrew 10 Dec). Written as the
   Proliner's own export from that library (Andrew's EYRE 2662 file): tabs,
   the Style is the location, hinge and lock children in the export's order,
   a lock backset (this library has LockBacksets), PassiveType on doubles,
   BlankDoorWxH_WxH as "WxH" or "WxH WxH" for a double. Not tried on the
   Proliner yet. What the stock upload refused is left out here too: the
   empty SwingType and MeasurementData. */
const GIDC = {
  hingeSizes: ['3', '3.5', '4.0'], hingeRadii: ['0.25', '0.625'],
  hinges: ['3 Inch 0.25 R', '3 Inch 0.625 R', '3.5 Inch 0.25 R', '3.5 Inch 0.625 R', '4.0 Inch 0.25 R', '4.0 Inch 0.625 R'],
  backsets: ['0.1563', '0.1875', '0.2188', '0.2500', '0.2813', '0.3125'],
  locks: ['NONE', 'Standard 2.375 BKST', 'Exterior 2.75 BKST', 'Dummy Sch STD 2.375 BKST', 'Dummy Sch Cust 2.375 BKST'],
  locksDouble: ['NONE', 'Standard 2.375 BKST', 'Exterior 2.75 BKST', 'Dummy Sch STD 2.375 BKST', 'Dummy Sch Cust 2.375 BKST',
                'Flush Bolt and Strike', 'FBS w STD Dummy', 'FBS w Cust Dummy'],
  astragals: ['0.000', '0.0938', '0.1250', '0.3750', '0.5000'],
  lock: 'Standard 2.375 BKST', passive: 'Dummy Sch STD 2.375 BKST', hinge: '3 Inch 0.25 R',
  // the library's only FloorRefs item is Existing
  floorRef: 'Existing'
};
// "3.5 Inch 0.625 R" (how the app keeps it) to the library's own item ("4.0 Inch 0.25 R")
function gidcHinge(t){
  const m = /([\d.]+)\s*Inch\s*([\d.]+)\s*R/i.exec(t || ''); if(!m) return GIDC.hinge;
  return GIDC.hinges.find(h => { const k = /([\d.]+)\s*Inch\s*([\d.]+)\s*R/.exec(h); return +k[1] === +m[1] && +k[2] === +m[2]; }) || GIDC.hinge;
}
/* Final Measure 1.28.2, Andrew 19 Dec: a double swing sold with a Dummy handle
   (the handle type as changed at the house, else as sold) has the active door
   default to Dummy Sch STD 2.375 BKST too, not the standard lock */
const handleTypeOf = r => { const f = r.final || {}; return String((f.handle === 'changed' && f.newHandle && f.newHandle.handleType) || (r.sold || {}).handleType || r.handleType || ''); };
const gidcActiveDefault = r => isDouble(r) && /^\s*dummy\s*$/i.test(handleTypeOf(r)) ? GIDC.passive : GIDC.lock;
const gidcLock = (r, passive) => { const f = r.final || {}, L = isDouble(r) ? GIDC.locksDouble : GIDC.locks;
  const v = passive ? f.lockP : f.lock; return L.indexOf(v) >= 0 ? v : passive ? GIDC.passive : gidcActiveDefault(r); };
/* Final Measure 1.31.1, Andrew 22 Dec: a double swing gets a handle height
   field. The Proliner measures a single's handle on the door, but not a
   double's, so the height typed in Final Measure goes into the opening's
   LockPos field (GIDC Options 5.0), where the measured files carry 36 or 37.
   Singles are left as they were. */
const LOCK_HEIGHTS = ['34', '35', '36', '37', '38'], LOCK_HEIGHT = '36';
const lockHeight = r => { const v = String((r.final || {}).lockH || ''); return LOCK_HEIGHTS.indexOf(v) >= 0 ? v : LOCK_HEIGHT; };
const gidcLockBackset = t => /2\.75/.test(t) ? '2.75' : '2.375';
function gidcMeasurement(r){
  const dbl = isDouble(r), sw = swingOf(r), tag = dbl ? 'InteriorDouble' : 'Interior', T = n => '\t'.repeat(n);
  const hand = sw.hand || 'Right', f = r.final || {};
  const hinges = f.hQty || r.hQty || 2, lock = gidcLock(r, false), none = lock === 'NONE';
  const backset = GIDC.backsets.indexOf(f.hBackset) >= 0 ? f.hBackset : '0.2500';
  const z = stockSize(r);
  return T(3) + '<Measurement Name="' + x(r.opening) + '">\n' +
    T(4) + '<CornerPoints>No</CornerPoints>\n' +
    T(4) + '<' + tag + '>\n' +
    T(5) + '<TemplateName/>\n' +
    T(5) + '<OpeningTolerance Approved="Yes">0.4000</OpeningTolerance>\n' +
    T(5) + '<OpeningBottomTolerance>0.7500</OpeningBottomTolerance>\n' +
    T(5) + '<OpeningTopTolerance>0.4000</OpeningTopTolerance>\n' +
    T(5) + (dbl ? '<DoorTolerance ActiveApproved="Yes" PassiveApproved="Yes">0.4000</DoorTolerance>\n' : '<DoorTolerance Approved="Yes">0.4000</DoorTolerance>\n') +
    T(5) + '<DoorBottomTolerance>0.7500</DoorBottomTolerance>\n' +
    T(5) + '<DoorTopTolerance>0.4000</DoorTopTolerance>\n' +
    T(5) + '<ProlinerPosition>Outside</ProlinerPosition>\n' +
    T(5) + '<SwingDirection>' + (sw.way || 'Inside') + '</SwingDirection>\n' +
    T(5) + '<Handing>' + hand + '</Handing>\n' +
    T(5) + '<Style>' + x(r.location || '') + '</Style>\n' +
    T(5) + '<Thickness>' + thick(r) + '</Thickness>\n' +
    T(5) + '<Reveal>0.0940</Reveal>\n' + T(5) + '<TopReveal>0.0940</TopReveal>\n' +
    T(5) + '<FloorReveal>' + floorRevealOf(r) + '</FloorReveal>\n' + T(5) + '<FloorOffset>0.0000</FloorOffset>\n' +
    T(5) + '<FloorReference>' + GIDC.floorRef + '</FloorReference>\n' +
    T(5) + '<Hinges>\n' + T(6) + '<Quantity>' + x(hinges) + '</Quantity>\n' + T(6) + '<Backset>' + backset + '</Backset>\n' +
      T(6) + '<Type>' + x(gidcHinge(f.hSize || r.hSize)) + '</Type>\n' + T(6) + '<Measure>Yes</Measure>\n' +
      (dbl ? '' : T(6) + '<Side>' + (hand === 'Right' ? 'Left' : 'Right') + '</Side>\n') + T(5) + '</Hinges>\n' +
    T(5) + '<Locks>\n' + T(6) + '<Quantity>' + (none && !dbl ? 0 : 1) + '</Quantity>\n' + T(6) + '<Backset>' + gidcLockBackset(lock) + '</Backset>\n' +
      T(6) + '<Type>' + x(lock) + '</Type>\n' +
      (dbl ? T(6) + '<PassiveType>' + x(gidcLock(r, true)) + '</PassiveType>\n' : T(6) + '<Measure>' + (none ? 'No' : 'Yes') + '</Measure>\n') +
      T(5) + '</Locks>\n' +
    (dbl ? T(5) + '<ActiveSide>' + hand + '</ActiveSide>\n' + T(5) + '<Type>Symmetrical</Type>\n' +
           T(5) + '<Split>0.0000</Split>\n' + T(5) + '<Astragal>' + astragalOf(r, GIDC.astragals) + '</Astragal>\n' : '') +
    T(4) + '</' + tag + '>\n' +
    T(4) + '<BlankDoorWxH_WxH>' + (z ? z.name + (dbl ? ' ' + z.name : '') : '') + '</BlankDoorWxH_WxH>\n' +
    T(4) + '<HingePos/>\n' + T(4) + (dbl ? '<LockPos>' + lockHeight(r) + '</LockPos>\n' : '<LockPos/>\n') +
    T(3) + '</Measurement>\n';
}
function gidcPreset(o, when){
  const d = when || new Date(), p = n => String(n).padStart(2, '0');
  const stampNow = p(d.getDate()) + '-' + p(d.getMonth() + 1) + '-' + d.getFullYear() + ' ' + p(d.getHours()) + ':' + p(d.getMinutes()) + ':' + p(d.getSeconds());
  const rows = ((o.form && o.form.rows) || []).filter(inFile);
  return '<?xml version="1.0" encoding="UTF-8"?>\n<ProlinerDoor Version="GIDC Options 5.0" Unit="inch">\n' +
    '\t<Project Name="' + x(stockName(o)) + '" DateTime="' + stampNow + '">\n' +
    '\t\t<Measurements>\n' + rows.map(gidcMeasurement).join('') + '\t\t</Measurements>\n' +
    '\t\t<ProjectNumber/>\n\t\t<Customer/>\n\t\t<Street/>\n\t\t<City/>\n\t\t<Phone/>\n\t\t<SiteContact/>\n' +
    '\t</Project>\n</ProlinerDoor>\n';
}

/* PROLINER STOCK END */

const LIBS = {
  gidc: {version:'GIDC Options 5.0', reveal:'0.0940', floorRef:'Existing', lockBackset: '2.375',
    style: r => r.location || '', hinge: t => t || '3 Inch 0.625 R',
    lock: dbl => dbl ? 'Dummy Sch Cust 2.375 BKST' : 'Standard 2.375 BKST', passive: () => 'Dummy Sch Cust 2.375 BKST',
    fields: () => '\t\t\t\t<HingePos/>\n\t\t\t\t<LockPos>36</LockPos>\n'},
  stock: {version:'1.0', reveal:'0.0938', floorRef:'Carpet',
    style: stockStyle, hinge: stockHinge,
    lock: () => 'Standard_lock', passive: () => 'None',
    // the stock library has one Backsets list (0.1563 to 0.3125) and the Proliner refused the
    // lock's 2.375 as "unknown backset" (Andrew, 10 Dec), so the lock carries one from that list
    lockBackset: '0.2188',
    fields: r => '\t\t\t\t<Location>' + x(r.location || '') + '</Location>\n\t\t\t\t<ProductionProfile>Production1</ProductionProfile>\n\t\t\t\t<BlankDoor/>\n'}
};
let LIB = LIBS.gidc;

function measurement(r){
  const dbl = isDouble(r), sw = swingOf(r), tag = dbl ? 'InteriorDouble' : 'Interior';
  const hinges = (r.final && r.final.hQty) || r.hQty || 2, hType = LIB.hinge((r.final && r.final.hSize) || r.hSize || '');
  const lock = LIB.lock(dbl);
  return '\t\t\t<Measurement Name="' + x(r.opening) + '">\n' +
    '\t\t\t\t<CornerPoints>No</CornerPoints>\n' +
    '\t\t\t\t<' + tag + '>\n' +
    '\t\t\t\t\t<TemplateName/>\n' +
    '\t\t\t\t\t<OpeningTolerance Approved="Yes">0.4000</OpeningTolerance>\n' +
    '\t\t\t\t\t<OpeningBottomTolerance>0.7500</OpeningBottomTolerance>\n' +
    '\t\t\t\t\t<OpeningTopTolerance>0.4000</OpeningTopTolerance>\n' +
    (dbl ? '\t\t\t\t\t<DoorTolerance ActiveApproved="Yes" PassiveApproved="Yes">0.4000</DoorTolerance>\n'
         : '\t\t\t\t\t<DoorTolerance Approved="Yes">0.4000</DoorTolerance>\n') +
    '\t\t\t\t\t<DoorBottomTolerance>0.7500</DoorBottomTolerance>\n' +
    '\t\t\t\t\t<DoorTopTolerance>0.4000</DoorTopTolerance>\n' +
    '\t\t\t\t\t<ProlinerPosition>Outside</ProlinerPosition>\n' +
    '\t\t\t\t\t<SwingDirection>' + x(sw.way || 'Inside') + '</SwingDirection>\n' +
    '\t\t\t\t\t<Handing>' + x(sw.hand || 'Right') + '</Handing>\n' +
    '\t\t\t\t\t<Style>' + x(LIB.style(r)) + '</Style>\n' +
    '\t\t\t\t\t<Thickness>' + thick(r) + '</Thickness>\n' +
    '\t\t\t\t\t<Reveal>' + LIB.reveal + '</Reveal>\n\t\t\t\t\t<TopReveal>' + LIB.reveal + '</TopReveal>\n' +
    '\t\t\t\t\t<FloorReveal>0.5000</FloorReveal>\n\t\t\t\t\t<FloorOffset>0.0000</FloorOffset>\n' +
    '\t\t\t\t\t<FloorReference>' + LIB.floorRef + '</FloorReference>\n' +
    '\t\t\t\t\t<Hinges>\n\t\t\t\t\t\t<Quantity>' + x(hinges) + '</Quantity>\n\t\t\t\t\t\t<Backset>0.2188</Backset>\n' +
    '\t\t\t\t\t\t<Type>' + x(hType) + '</Type>\n\t\t\t\t\t\t<Measure>Yes</Measure>\n' +
    (dbl ? '' : '\t\t\t\t\t\t<Side>' + (sw.hand === 'Right' ? 'Left' : 'Right') + '</Side>\n') +
    '\t\t\t\t\t</Hinges>\n' +
    '\t\t\t\t\t<Locks>\n\t\t\t\t\t\t<Quantity>1</Quantity>\n\t\t\t\t\t\t<Backset>' + LIB.lockBackset + '</Backset>\n' +
    '\t\t\t\t\t\t<Type>' + lock + '</Type>\n' +
    (dbl ? '\t\t\t\t\t\t<PassiveType>' + LIB.passive() + '</PassiveType>\n' : '\t\t\t\t\t\t<Measure>Yes</Measure>\n') +
    '\t\t\t\t\t</Locks>\n' +
    (dbl ? '\t\t\t\t\t<ActiveSide>' + x(sw.hand || 'Left') + '</ActiveSide>\n\t\t\t\t\t<SwingType/>\n' +
           '\t\t\t\t\t<Type>Symmetrical</Type>\n\t\t\t\t\t<Split>0.0000</Split>\n\t\t\t\t\t<Astragal>0.0000</Astragal>\n' : '') +
    '\t\t\t\t</' + tag + '>\n' +
    LIB.fields(r) +
    '\t\t\t</Measurement>\n';
}

function stamp(d){
  const p = n => String(n).padStart(2, '0');
  return p(d.getDate()) + '-' + p(d.getMonth() + 1) + '-' + d.getFullYear() + ' ' + p(d.getHours()) + ':' + p(d.getMinutes()) + ':' + p(d.getSeconds());
}
// one order: { order_ref, access_order_no, customer_addr, customer_city, form:{rows} }
function prolinerPreset(o, when, lib){
  LIB = LIBS[lib || 'gidc'] || LIBS.gidc;
  const rows = ((o.form && o.form.rows) || []).filter(isSwing);
  const last = String(o.order_ref || '').trim().split(/\s+/).pop() || 'ORDER';
  const name = (last.toUpperCase() + ' ' + (o.access_order_no || '')).trim();
  return '<?xml version="1.0" encoding="UTF-8"?>\n' +
    '<ProlinerDoor Version="' + x(LIB.version) + '" Unit="inch">\n' +
    '\t<Project Name="' + x(name) + '" DateTime="' + stamp(when || new Date()) + '">\n' +
    '\t\t<Measurements>\n' + rows.map(measurement).join('') + '\t\t</Measurements>\n' +
    '\t\t<ProjectNumber>' + x(o.access_order_no || '') + '</ProjectNumber>\n' +
    '\t\t<Customer>' + x(o.order_ref || '') + '</Customer>\n' +
    '\t\t<Street>' + x(o.customer_addr || '') + '</Street>\n' +
    '\t\t<City>' + x(o.customer_city || '') + '</City>\n' +
    '\t\t<Phone/>\n\t\t<SiteContact/>\n' +
    '\t</Project>\n</ProlinerDoor>\n';
}
// a real Proliner export with what was measured taken out, everything else kept as it was
function stripMeasured(xml){
  return xml.replace(/\s*<MeasurementData[\s\S]*?<\/MeasurementData>/g, '')
            .replace(/\s*<BlankDoorWxH_WxH>[^<]*<\/BlankDoorWxH_WxH>/g, '');
}
module.exports = {prolinerPreset, stockPreset, gidcPreset, stripMeasured};

if(require.main === module){
  const a = process.argv.slice(2);
  let lib = 'gidc'; if(a[0] === '--lib'){ lib = a[1]; a.splice(0, 2); }
  if(a[0] === '--strip') process.stdout.write(stripMeasured(fs.readFileSync(a[1], 'utf8')));
  else if(lib === 'stock'){ const o = JSON.parse(fs.readFileSync(a[0], 'utf8')), k = a[1];
    process.stdout.write(stockPreset(o, k === 'singles' ? r => !isDouble(r) : k === 'doubles' ? isDouble : null, a[2])); }
  else process.stdout.write(gidcPreset(JSON.parse(fs.readFileSync(a[0], 'utf8'))));
}
