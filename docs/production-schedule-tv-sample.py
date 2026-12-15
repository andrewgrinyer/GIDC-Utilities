import json
cols = {
 "CUT": [("Decorator's White","",[("McMurray, Jan","5022","Sep 1",5,5,5)]),
         ("Extra White","",[("Harrison, Paul","4884","Jul 15",2,2,2),("SFD Major Moore, 17547","4937","Aug 5",1,1,1),("SFD Gomez, 8336","5051","Sep 22",19,12,9),("SFD Koppenwallner, 8880","5058","Sep 23",5,4,0),("CIN Whitehouse, 5531","5063","Sep 23",1,1,0),("CIN Ault, 3036","5102","Oct 5",2,2,0),("CIN Ramji, 6851","5104","Oct 5",8,6,0)]),
         ("Pure White","",[("SFD Sukienik, 3460","4991","Aug 19",4,4,0),("Cavalcanti, Roberta","5002","Aug 27",8,6,0),("CIN Morton, 6558","5066","Sep 23",2,2,0)]),
         ("Alabaster","",[("CIN Schultz, 309","5065","Sep 23",10,7,0)])],
 "PRIME": [("Extra White","",[("Baker, Michelle","4891","Jul 18",1,1,1),("Coyne, Susan","5006","Sep 5",2,2,2),("Sampagna, Nicole","5025","Sep 2",3,3,3),("Somer, Lucy","5041","Sep 16",5,4,2),("CIN Whitehouse, 5511","5061","Sep 23",1,1,0),("SFD Cozzan Remake, 6060","5091","Sep 30",2,1,0),("SFD Rudolph, 188","5095","Oct 1",2,2,0)]),
           ("Pure White","",[("SFD Sukienik, 3460","4991","Aug 19",4,4,0),("CIN Staubach, 713","5068","Sep 23",15,10,0)])],
 "PAINT": [("Extra White","",[("Harrison, Paul","4884","Jul 15",2,2,2),("SFD Major Moore, 17547","4937","Aug 5",1,1,1),("SFD Gomez, 8336","5052","Sep 22",19,12,12),("CIN Kovah, 2751","5054","Sep 22",2,2,0),("CIN Ault, 3036","5102","Oct 5",2,2,0)]),
           ("Pure White","",[("Cavalcanti, Roberta","5002","Aug 27",8,6,4),("CIN Merton, 6558","5066","Sep 23",2,2,0)]),
           ("Custom","SW 7101",[("SFD Scheiringer, 17555","5012","Aug 31",15,10,0)])],
 "PACKAGE": [("Custom","SW 7571",[("SFD Cortes Remake2, 4505","5017","Aug 31",5,3,3)]),
             ("Extra White","",[("SFD Abraham, 6938","4973","Aug 17",4,4,4),("SFD Harman, 3788","5028","Sep 8",25,18,11),("SFD Gomez, 8336","5052","Sep 22",19,12,0),("SFD Koppenwallner, 8880","5058","Sep 23",2,2,0),("SFD Cozzan Remake, 6050","5091","Sep 30",2,1,0)]),
             ("Pure White","",[("SFD Sukienik, 3460","4991","Aug 19",4,4,0),("SFD Pogrebinski, 300","5015","Aug 31",6,4,0)])],
}
sw = {"Decorator's White":"#F3F1EA","Extra White":"#FAFAF7","Pure White":"#F4F4F0","Alabaster":"#EDE6D6","Custom":"#8C8F8A"}
word = {"CUT":"Cut","PRIME":"Primed","PAINT":"Painted","PACKAGE":"Packed"}
title = {"CUT":"Cut","PRIME":"Prime","PAINT":"Paint","PACKAGE":"Packaging"}
tom = {"CUT":(28,19,2),"PRIME":(40,31,3),"PAINT":(45,33,6),"PACKAGE":(46,35,5)}
html=[]
for step,groups in cols.items():
    P=sum(r[3] for g in groups for r in g[2]); D=sum(r[4] for g in groups for r in g[2]); O=sum(len(g[2]) for g in groups)
    done=sum(r[5] for g in groups for r in g[2])
    more=""
    rows=[]
    for name,code,items in groups:
        rows.append(f'<div class="grp"><span class="sw" style="background:{sw[name]}"></span>{name}{(" · "+code) if code else ""}</div>')
        for c,o,s,p,d,x in items:
            cls="full" if x==d else ("part" if x else "none")
            pct=100*x/d
            rows.append(f'<div class="row {cls}"><div class="who"><b>{c}</b><i>{o} · Sold {s}</i></div><div class="n">{p}</div><div class="n">{d}</div><div class="st"><div class="pill">{"✓ " if x==d else ""}{x}/{d} {word[step].upper()}</div><div class="bar"><span style="width:{pct:.0f}%"></span></div></div></div>')
    tp,td,to=tom[step]
    html.append(f'''<section><header><div class="hd"><h2>{title[step]}</h2><div class="tot"><div><b>{P}</b><span>Panels</span></div><div><b>{D}</b><span>Doors</span></div><div><b>{O}</b><span>Orders</span></div></div></div>
<div class="prog"><div class="bar big"><span style="width:{100*done/D:.0f}%"></span></div><em>{done} of {D} doors {word[step].lower()}</em></div></header>
<div class="cols"><span>Client</span><span>Panels</span><span>Doors</span><span>Door Status</span></div>{"".join(rows)}
<footer>Tomorrow: <b>{tp}</b> Panels · <b>{td}</b> Doors · <b>{to}</b> Orders</footer></section>''')
page=f'''<!doctype html><html><head><meta charset="utf-8"><style>
*{{box-sizing:border-box;margin:0}}
body{{width:1920px;height:1080px;background:#F4F3F1;font-family:"Segoe UI",Inter,Helvetica,Arial,sans-serif;color:#17171A;padding:26px 30px}}
.top{{display:flex;align-items:center;justify-content:space-between;margin-bottom:20px}}
.top h1{{font-size:40px;font-weight:700;letter-spacing:.2px}} .top h1 span{{color:#C80000}}
.top .day{{font-size:30px;color:#3a3a40;font-weight:600}}
.live{{display:flex;align-items:center;gap:12px;font-size:22px;color:#4b4b52}} .dot{{width:16px;height:16px;border-radius:50%;background:#2F9E44;box-shadow:0 0 0 6px #2F9E4433}}
.clock{{font-size:40px;font-weight:700;margin-left:22px;color:#17171A}}
main{{display:grid;grid-template-columns:repeat(4,1fr);gap:20px;height:950px}}
section{{background:#fff;border-radius:14px;box-shadow:0 1px 0 #E2E2E6,0 4px 14px #0000000d;display:flex;flex-direction:column;overflow:hidden}}
section header{{padding:14px 18px 10px;border-top:8px solid #C80000;border-bottom:1px solid #E2E2E6}}
h2{{font-size:30px;font-weight:800;text-transform:uppercase;letter-spacing:2px}}
.hd{{display:flex;justify-content:space-between;align-items:flex-end}} .tot{{display:flex;gap:18px;text-align:center}} .tot b{{font-size:36px;font-weight:800;line-height:1}} .tot span{{display:block;font-size:13px;color:#6E6E76;text-transform:uppercase;letter-spacing:1px;margin-top:3px}}
.tot div:first-child b{{color:#C80000}}
.prog{{margin-top:12px}} .prog em{{font-style:normal;font-size:17px;color:#6E6E76}}
.bar{{height:6px;background:#EFEFF2;border-radius:4px;overflow:hidden;margin-top:5px}} .bar.big{{height:10px}} .bar span{{display:block;height:100%;background:#2F9E44}}
.cols,.row{{display:grid;grid-template-columns:minmax(0,1fr) 46px 44px 112px;align-items:center;gap:8px}}
.cols{{padding:7px 18px;font-size:12px;color:#6E6E76;text-transform:uppercase;letter-spacing:1px;background:#F6F6F7}} .cols span:nth-child(2),.cols span:nth-child(3){{text-align:center}}
.grp{{display:flex;align-items:center;gap:9px;padding:6px 18px 2px;font-size:14px;font-weight:700;color:#4b4b52;text-transform:uppercase;letter-spacing:.8px}}
.sw{{width:16px;height:16px;border-radius:4px;border:1px solid #c9c9cf}}
.row{{padding:3px 18px;border-bottom:1px solid #EFEFF2}}
.who b{{display:block;font-size:18px;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}} .who i{{font-style:normal;font-size:13px;color:#8a8a92}}
.n{{text-align:center;font-size:21px;font-weight:700}}
.pill{{white-space:nowrap;letter-spacing:-.2px;font-size:13.5px;font-weight:700;text-align:center;border-radius:20px;padding:3px 0}}
.none .pill{{background:#F1F1F3;color:#7a7a82}} .part .pill{{background:#FFF4D6;color:#8A5A00}} .part .bar span{{background:#E0A100}}
.full .pill{{background:#E3F4E6;color:#1F6E31}} .full .who b{{color:#1F6E31}}
footer{{margin-top:auto;padding:10px 18px;background:#F6F6F7;border-top:1px solid #E2E2E6;font-size:19px;color:#4b4b52}} footer b{{color:#17171A}}
</style></head><body>
<div class="top"><div><h1><span>GIDC</span> Production Schedule</h1></div><div class="day">Today · Monday, December 14, 2026</div>
<div class="live"><span class="dot"></span>Live · last change 10:41 AM<span class="clock">10:42</span></div></div>
<main>{"".join(html)}</main></body></html>'''
open('/tmp/tvsample/sample.html','w').write(page)
