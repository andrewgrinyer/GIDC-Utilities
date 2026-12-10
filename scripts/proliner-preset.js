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
//   node scripts/proliner-preset.js order.json > preset.xml       (a portal order's form)
//   node scripts/proliner-preset.js --strip export.xml > preset.xml (a real export, measurements taken out)
const fs = require('fs');

const x = v => String(v == null ? '' : v).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const isSwing = r => /swing|pre[\s-]*hung/i.test(r.doorType || '');
const isDouble = r => /double/i.test(r.doorType || '');
const thick = r => (/1\.75|1 3\/4/.test(r.productType || '') ? '1.750' : '1.375');
// our swing code is hand then way, LI = Left In; the sample pairs Handing with SwingDirection
function swingOf(r){
  const s = String((r.final && r.final.swing) || r.swing || (r.sold && r.sold.swing) || '').toUpperCase();
  return {hand: s[0] === 'L' ? 'Left' : s[0] === 'R' ? 'Right' : '', way: s[1] === 'I' ? 'Inside' : s[1] === 'O' ? 'Outside' : ''};
}

function measurement(r){
  const dbl = isDouble(r), sw = swingOf(r), tag = dbl ? 'InteriorDouble' : 'Interior';
  const hinges = (r.final && r.final.hQty) || r.hQty || 2, hType = (r.final && r.final.hSize) || r.hSize || '3 Inch 0.625 R';
  const lock = dbl ? 'Dummy Sch Cust 2.375 BKST' : 'Standard 2.375 BKST';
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
    '\t\t\t\t\t<Style>' + x(r.location || '') + '</Style>\n' +
    '\t\t\t\t\t<Thickness>' + thick(r) + '</Thickness>\n' +
    '\t\t\t\t\t<Reveal>0.0940</Reveal>\n\t\t\t\t\t<TopReveal>0.0940</TopReveal>\n' +
    '\t\t\t\t\t<FloorReveal>0.5000</FloorReveal>\n\t\t\t\t\t<FloorOffset>0.0000</FloorOffset>\n' +
    '\t\t\t\t\t<FloorReference>Existing</FloorReference>\n' +
    '\t\t\t\t\t<Hinges>\n\t\t\t\t\t\t<Quantity>' + x(hinges) + '</Quantity>\n\t\t\t\t\t\t<Backset>0.2188</Backset>\n' +
    '\t\t\t\t\t\t<Type>' + x(hType) + '</Type>\n\t\t\t\t\t\t<Measure>Yes</Measure>\n' +
    (dbl ? '' : '\t\t\t\t\t\t<Side>' + (sw.hand === 'Right' ? 'Left' : 'Right') + '</Side>\n') +
    '\t\t\t\t\t</Hinges>\n' +
    '\t\t\t\t\t<Locks>\n\t\t\t\t\t\t<Quantity>1</Quantity>\n\t\t\t\t\t\t<Backset>2.375</Backset>\n' +
    '\t\t\t\t\t\t<Type>' + lock + '</Type>\n' +
    (dbl ? '\t\t\t\t\t\t<PassiveType>' + lock + '</PassiveType>\n' : '\t\t\t\t\t\t<Measure>Yes</Measure>\n') +
    '\t\t\t\t\t</Locks>\n' +
    (dbl ? '\t\t\t\t\t<ActiveSide>' + x(sw.hand || 'Left') + '</ActiveSide>\n\t\t\t\t\t<SwingType/>\n' +
           '\t\t\t\t\t<Type>Symmetrical</Type>\n\t\t\t\t\t<Split>0.0000</Split>\n\t\t\t\t\t<Astragal>0.0000</Astragal>\n' : '') +
    '\t\t\t\t</' + tag + '>\n' +
    '\t\t\t\t<HingePos/>\n\t\t\t\t<LockPos>36</LockPos>\n' +
    '\t\t\t</Measurement>\n';
}

function stamp(d){
  const p = n => String(n).padStart(2, '0');
  return p(d.getDate()) + '-' + p(d.getMonth() + 1) + '-' + d.getFullYear() + ' ' + p(d.getHours()) + ':' + p(d.getMinutes()) + ':' + p(d.getSeconds());
}
// one order: { order_ref, access_order_no, customer_addr, customer_city, form:{rows} }
function prolinerPreset(o, when){
  const rows = ((o.form && o.form.rows) || []).filter(isSwing);
  const last = String(o.order_ref || '').trim().split(/\s+/).pop() || 'ORDER';
  const name = (last.toUpperCase() + ' ' + (o.access_order_no || '')).trim();
  return '<?xml version="1.0" encoding="UTF-8"?>\n' +
    '<ProlinerDoor Version="GIDC Options 5.0" Unit="inch">\n' +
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
module.exports = {prolinerPreset, stripMeasured};

if(require.main === module){
  const a = process.argv.slice(2);
  if(a[0] === '--strip') process.stdout.write(stripMeasured(fs.readFileSync(a[1], 'utf8')));
  else process.stdout.write(prolinerPreset(JSON.parse(fs.readFileSync(a[0], 'utf8'))));
}
