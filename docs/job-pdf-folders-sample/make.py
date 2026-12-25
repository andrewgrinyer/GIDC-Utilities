import html
E=html.escape
CSS='''@page{size:Letter;margin:.45in .5in .7in}
*{box-sizing:border-box}body{margin:0;font-family:Helvetica,Arial,sans-serif;color:#1a1a1a;font-size:9.5px}
.top{display:flex;justify-content:space-between;border-bottom:1.2px solid #1a1a1a;padding-bottom:8px}.top img{height:40px}
.addr{text-align:right;color:#6b6b6b;font-size:8.5px;line-height:1.35}
h1{font-size:20px;margin:12px 0 4px;display:flex;align-items:baseline;gap:12px}h1 small{font-size:9px;font-weight:normal;color:#6b6b6b}
h2{font-size:8px;letter-spacing:.3px;text-transform:uppercase;color:#b5121b;margin:14px 0 4px;border-bottom:.8px solid #b5121b;padding-bottom:2px}
.grid{display:grid;grid-template-columns:repeat(3,1fr);column-gap:14px}
.kv{display:flex;border-bottom:.5px solid #e2e2e2;padding:3px 0;break-inside:avoid}.kv .k{width:46%;font-size:7.5px;font-weight:bold;color:#6b6b6b;text-transform:uppercase;letter-spacing:.2px;padding-top:1px}.kv .v{flex:1}
.kv.ch .v{background:#fff3b0;padding:0 2px}
.door{border:.8px solid #c8c8c8;margin-top:8px;break-inside:avoid}
.door .hd{background:#f2f2f2;padding:4px 8px;font-weight:bold;font-size:10.5px;display:flex;justify-content:space-between}
.door .hd span{font-weight:normal;color:#6b6b6b;font-size:8.5px}
.door .bd{padding:2px 8px 6px}
.sub{font-size:7.5px;font-weight:bold;color:#444;text-transform:uppercase;margin:6px 0 1px;letter-spacing:.3px}
.note{font-size:9.5px;line-height:1.45;margin-top:6px}
.tag{display:inline-block;border:1px solid #b5121b;color:#b5121b;font-size:7.5px;font-weight:bold;padding:0 5px;border-radius:2px}
.foot{position:fixed;left:0;right:0;bottom:-.45in;border-top:.6px solid #c8c8c8;padding-top:4px;text-align:center;font-size:7.5px;color:#444}
.foot b,.foot .red{color:#b5121b}
.sig{margin-top:22px;display:flex;gap:40px;break-inside:avoid}.sig>div{flex:1;border-top:.8px solid #1a1a1a;padding-top:3px;font-size:8px;color:#555}
.pen{font-family:"Times New Roman",serif;font-style:italic;font-size:20px;color:#14213d;height:26px}
'''
HEAD='<div class="top"><img src="grinyer-logo.png"><div class="addr">1177 Franklin Blvd<br>Cambridge, ON<br>877 566 4052</div></div>'
def foot(t): return f'<div class="foot">For More Information, Contact <b>Grinyer Interior Doors &amp; Closets</b> &nbsp;|&nbsp; info@grinyer.ca &nbsp;|&nbsp; 877 566 4052<div class="red">{t}</div></div>'
def kv(pairs,changed=()):
    return ''.join(f'<div class="kv{" ch" if k in changed else ""}"><div class="k">{E(k)}</div><div class="v">{E(str(v))}</div></div>' for k,v in pairs)
def grid(pairs,changed=()): return f'<div class="grid">{kv(pairs,changed)}</div>'
def page(body,ft): return f'<!DOCTYPE html><html><head><meta name="foot" content="{E(ft)}"><style>{CSS}</style></head><body>{HEAD}{body}</body></html>'

job=[('Customer','Jane Sample'),('Address','12 Main St'),('City','Cambridge, ON N1R 1A1'),('Phone','519 555 0100'),('Email','jane.sample@example.com'),('Date','December 24, 2026'),
('Sales Representative','Mike Sales'),('Lead Time','4 To 6 Weeks'),('Document Type','Sales Contract'),('Measured','In Home Measurement'),('Started','10:12 AM Eastern'),('Locked','11:52 AM Eastern'),
('Estimate No.','5309'),('Condo','No'),('Tear Out','No Charge Tear Out And Rough Patch')]
ops=[
 dict(n=1,loc='Foyer Closet',f=[('Quantity',1),('Existing Door','Bypass'),('Opening Condition','Jamb'),('Opening Width','48 1/4"'),('Opening Height','80 1/2"'),('Door Type','Bifold'),
  ('Product Type','1.375 Hollow'),('Door Style','Bonneville'),('Supplier Size','4/0 x 6/8 Pair'),('Fold Direction','Pair, Folds Both Ways'),('Jamb Install','N/A'),('Router And Stop','NO'),
  ('Re Rail','NO'),('Re Stile','NO'),('Handle Type','Bifold Knob'),('Handle Style','N/A'),('Hardware Finish','Satin Nickel'),('Paint Colour','Pure White'),('Install','YES'),('Floor','Carpet'),('Note','Old Bypass Track To Be Removed')]),
 dict(n=2,loc='Main Bedroom',f=[('Quantity',1),('Existing Door','Swing'),('Opening Condition','Rough Opening'),('Jamb Width','4 5/8"'),('Opening Width','32 1/8"'),('Opening Height','82"'),
  ('Door Type','Pre Hung Swing'),('Product Type','1.375 Solid'),('Door Style','Bonneville'),('Supplier Size','2/10 x 6/8'),('Swing','Left In'),('Hinge Match','Satin Nickel'),('Jamb Install','4.625'),
  ('Router And Stop','YES'),('Re Rail','NO'),('Re Stile','NO'),('Handle Type','Passage'),('Handle Style','R Latitude Collins'),('Hardware Finish','Satin Nickel'),('Paint Colour','Pure White'),('Install','YES'),('Floor','Hardwood')]),
 dict(n=3,loc='Main Bedroom Closet',f=[('Quantity',1),('Existing Door','Bypass'),('Opening Condition','Drywall'),('Opening Width','72 1/2"'),('Opening Height','89 3/4"'),('Door Type','Bypass'),
  ('Product Type','1.375 Hollow'),('Door Style','Bonneville'),('Supplier Size','2 @ 3/0 x 7/0'),('Mix Door Types','No'),('Third Track','No'),('Middle Door Finger Pulls','N/A'),('Oversized Valance Build Down','Yes'),
  ('Front Door','Left Door In Front'),('Jamb Install','N/A'),('Router And Stop','NO'),('Handle Type','Finger Pull Round'),('Handle Style','N/A'),('Hardware Finish','Satin Nickel'),('Paint Colour','Pure White'),('Install','YES'),('Note','Bulk Head Over Opening')]),
 dict(n=4,loc='Hall Linen',f=[('Quantity',1),('Existing Door','Swing'),('Opening Condition','Jamb'),('Opening Width','24 1/4"'),('Opening Height','80 1/4"'),('Door Type','Swing Slab'),
  ('Product Type','1.375 Hollow'),('Door Style','Bonneville'),('Supplier Size','2/0 x 6/8'),('Swing','Right In'),('Hinge Match','Satin Nickel'),('Jamb Install','N/A'),('Router And Stop','NO'),
  ('Re Rail','1"'),('Re Stile','NO'),('Handle Type','Passage'),('Handle Style','R Latitude Collins'),('Hardware Finish','Satin Nickel'),('Paint Colour','Pure White'),('Install','YES'),('Note','Existing Jamb Stays')]),
 dict(n=5,loc='Laundry',f=[('Quantity',2),('Existing Door','Bifold'),('Opening Condition','Jamb'),('Opening Width','36"'),('Opening Height','80"'),('Door Type','Bifold'),
  ('Product Type','1.375 Hollow'),('Door Style','Bonneville'),('Supplier Size','3/0 x 6/8 Pair (2 @ 1/6)'),('Fold Direction','Folds To The Left'),('Jamb Install','N/A'),('Router And Stop','NO'),
  ('Re Rail','NO'),('Re Stile','NO'),('Handle Type','Bifold Knob'),('Handle Style','N/A'),('Hardware Finish','Satin Nickel'),('Paint Colour','Pure White'),('Install','YES'),('Floor','Tile')]),
]
closet=[('Closet','Main Bedroom Walk In'),('Type','Walk In'),('Back Wall','96"'),('Left Wall','60"'),('Right Wall','60"'),('Ceiling Height','96"'),('Finish','White'),('Pole Finish','Chrome'),
 ('Thickness','3/4"'),('Material Depth','14"'),('Accessories','Belt, Tie'),('Backing','No'),('Notched','Yes'),('Adjustment Holes','Yes'),('Drawer Guides','Full'),('Drawer Style','Shaker'),
 ('Wall Marks','Window, 30" From Corner, 36" Wide, 40" Off Floor'),('Design','5309 Sample Closet Design Rev 1 DRAFT')]
b=f'<h1>Initial Measurement <small>Estimate 5309 &nbsp;<span class="tag">ORIGINAL MEASUREMENTS, LOCKED</span></small></h1><h2>Job</h2>{grid(job)}'
b+='<h2>Openings As Measured (Every Detail Recorded)</h2>'
for o in ops: b+=f'<div class="door"><div class="hd">Opening {o["n"]}, {E(o["loc"])}<span>{E(dict(o["f"])["Door Type"])}</span></div><div class="bd">{grid(o["f"])}</div></div>'
b+='<h2>Removed Openings</h2><div class="note">None.</div>'
b+=f'<h2>Closets</h2><div class="door"><div class="hd">Main Bedroom Walk In<span>Closet Organizer</span></div><div class="bd">{grid(closet)}</div></div>'
b+='<h2>Special Materials And Rework</h2>'+grid([('Line 1','Remove Old Bypass Track, Qty 1'),('Line 2','None'),('Line 3','None')])
b+='<div class="note">These are the measurements and choices as recorded in the home, before any estimate was priced. They are locked in the Quotation Utility and never change afterwards. Prices are on the estimate.</div>'
open('/tmp/samp/html/initial2.html','w').write(page(b,'Initial Measurement For Estimate 5309. Saved Automatically To The Customer Quotation Folder.'))

# final
fjob=[('Customer','Jane Sample'),('Address','12 Main St, Cambridge, ON N1R 1A1'),('Phone','519 555 0100'),('Order No.','5309'),('Contract Signed','December 28, 2026'),('Sales Representative','Mike Sales'),
 ('Measured By','Kevin Tech, Measure Tech'),('Final Measure','January 4, 2027, 9:40 AM Eastern'),('Confirmed','January 4, 2027, 10:58 AM Eastern'),('Change Orders','Change Order 001, Signed At The House'),('Paint Sign Off','Signed By Jane Sample'),('Openings','5')]
def three(w,h): return [('Width Top',w[0]),('Width Middle',w[1]),('Width Bottom',w[2]),('Height Left',h[0]),('Height Middle',h[1]),('Height Right',h[2])]
fops=[
 dict(n=1,loc='Foyer Closet',t='Bifold',ch=('Opening Width Used',),f=[('Estimate Opening','48 1/4" x 80 1/2"')]+three(('48 1/8"','48 1/4"','48 1/8"'),('80 3/8"','80 1/2"','80 1/2"'))+[('Diagonals','93 1/4" / 93 3/8"'),
  ('Opening Width Used','48 1/8"'),('Opening Height Used','80 3/8"'),('Door Size','2 @ 2/0 x 6/8'),('Thickness','1 3/8"'),('Floor Reveal','1/2"'),('Fold Direction','Pair, Folds Both Ways'),
  ('Bifold Trim','Left And Right'),('Trim Left','80 3/8"'),('Trim Right','80 3/8"'),('Top Mini Valance','47 3/8"'),('Door Style','Bonneville'),('Paint Colour','Pure White'),('Handle','Bifold Knob, Satin Nickel, Correct'),('Note','New Carpet Coming, Same Height')]),
 dict(n=2,loc='Main Bedroom',t='Pre Hung Swing',ch=('Paint Colour','Opening Width Used'),f=[('Estimate Opening','32 1/8" x 82"')]+three(('32 1/4"','32 1/4"','32 1/8"'),('82 1/8"','82"','82"'))+[('Diagonals','88 1/8" / 88 1/4"'),
  ('Opening Width Used','32 1/4"'),('Opening Height Used','82 1/8"'),('Door Size','2/10 x 6/8'),('Slab Width','33.750'),('Thickness','1 3/8"'),('Jamb','4 5/8"'),('Floor Reveal','3/8"'),
  ('Swing','Left In'),('Hinges','3, 3.5", Backset 0.2500'),('Proliner Handle','Passage, Schlage F Series'),('Handle','Passage, Latitude Collins, Satin Nickel, Correct'),('Door Style','Bonneville'),('Paint Colour','Chantilly Lace (Was Pure White)')]),
 dict(n=3,loc='Main Bedroom Closet',t='Bypass',ch=(),f=[('Estimate Opening','72 1/2" x 89 3/4"')]+three(('72 1/2"','72 1/2"','72 1/2"'),('89 5/8"','89 3/4"','89 3/4"'))+[('Diagonals','114 7/8" / 115"'),
  ('Opening Width Used','72 1/2"'),('Opening Height Used','89 5/8"'),('Door Size','2 @ 3/0 x 7/0'),('Thickness','1 3/8"'),('Front Door','Left Door In Front'),('Valance Width','72 1/2"'),('Oversize Valance Build Down','Yes'),
  ('Bump Stop Left','88 7/8"'),('Bump Stop Right','88 7/8"'),('Floor Reveal','1/2"'),('Door Style','Bonneville'),('Paint Colour','Pure White'),('Handle','Finger Pull Round, Satin Nickel, Correct')]),
 dict(n=4,loc='Hall Linen',t='Swing Slab',ch=(),f=[('Estimate Opening','24 1/4" x 80 1/4"')]+three(('24 1/4"','24 1/4"','24 1/4"'),('80 1/4"','80 1/4"','80 1/8"'))+[('Diagonals','83 3/4" / 83 3/4"'),
  ('Opening Width Used','24 1/4"'),('Opening Height Used','80 1/4"'),('Door Size','2/0 x 6/8'),('Slab Width','24.000'),('Thickness','1 3/8"'),('Re Rail','1"'),('Floor Reveal','1/2"'),
  ('Swing','Right In'),('Hinges','2, 3.5", Backset 0.2500'),('Proliner Handle','Passage, Schlage F Series'),('Handle','Passage, Latitude Collins, Satin Nickel, Correct'),('Door Style','Bonneville'),('Paint Colour','Pure White')]),
 dict(n=5,loc='Laundry',t='Bifold',ch=(),f=[('Estimate Opening','36" x 80"')]+three(('36"','36"','36"'),('80"','80"','80"'))+[('Diagonals','87 5/8" / 87 5/8"'),
  ('Opening Width Used','36"'),('Opening Height Used','80"'),('Door Size','2 @ 1/6 x 6/8'),('Thickness','1 3/8"'),('Floor Reveal','1/2"'),('Fold Direction','Folds To The Left'),
  ('Bifold Trim','Left And Right'),('Trim Left','80"'),('Trim Right','80"'),('Top Mini Valance','35 1/4"'),('Door Style','Bonneville'),('Paint Colour','Pure White'),('Handle','Bifold Knob, Satin Nickel, Correct')]),
]
b=f'<h1>Final Measurement Report <small>Order 5309</small></h1><h2>Order</h2>{grid(fjob)}<h2>Doors As Finally Measured (Every Detail Recorded)</h2>'
for o in fops: b+=f'<div class="door"><div class="hd">Door {o["n"]}, {E(o["loc"])}<span>{E(o["t"])}</span></div><div class="bd">{grid(o["f"],o["ch"])}</div></div>'
b+=f'<h2>Closets</h2><div class="door"><div class="hd">Main Bedroom Walk In<span>Closet Organizer</span></div><div class="bd">{grid([("Back Wall","96 1/8\""),("Left Wall","60\""),("Right Wall","59 7/8\""),("Ceiling Height","96 1/4\""),("Baseboard","4 1/2\""),("Design Checked","5309 Sample Closet Design Rev 3"),("Note","Window Confirmed 30\" From Corner")])}</div></div>'
b+='<h2>Change Order 001</h2>'+grid([('Door','2 Main Bedroom'),('Change','Paint Colour'),('Was','Pure White'),('Now','Chantilly Lace'),('Price Change','None'),('Signed','Jane Sample At The House')])
b+='<div class="note"><span style="background:#fff3b0;padding:0 3px">Yellow</span> = Different From The Signed Contract.</div>'
b+='<div class="sig"><div><div class="pen">Kevin Tech</div>Kevin Tech, Measure Tech</div><div><div class="pen">Jane Sample</div>Jane Sample, Customer, January 4, 2027</div></div>'
open('/tmp/samp/html/final2.html','w').write(page(b,'Final Measurement Report For Order 5309. Saved Automatically To The Customer Sold Orders Folder.'))
