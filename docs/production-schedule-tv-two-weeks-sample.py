import random
random.seed(4)
names=["McMurray, Jan","Harrison, Paul","SFD Major Moore, 17547","SFD Gomez, 8336","SFD Koppenwallner, 8880","CIN Whitehouse, 5531","CIN Ault, 3036","CIN Ramji, 6851","SFD Sukienik, 3460","Cavalcanti, Roberta","CIN Morton, 6558","CIN Schultz, 309","Baker, Michelle","Coyne, Susan","Sampagna, Nicole","Somer, Lucy","SFD Rudolph, 188","CIN Staubach, 713","CIN Kovah, 2751","SFD Scheiringer, 17555","SFD Abraham, 6938","SFD Harman, 3788","SFD Pogrebinski, 300","CDC Strassburger, 4125","CDC Fenwick, 1132","PIT Disanti, 837","Nantais, Nicole","CIN York, 870","Campagnolo, Katie","Sanders, Gerald"]
colours=["Extra White","Extra White","Extra White","Pure White","Pure White","Alabaster","Custom"]
weeks=[[("Mon","Dec 14"),("Tue","Dec 15"),("Wed","Dec 16"),("Thu","Dec 17")],[("Mon","Dec 21"),("Tue","Dec 22"),("Wed","Dec 23"),("Thu","Dec 24")]]
steps=[("CUT","Cut"),("PRIME","Primed"),("PAINT","Painted"),("PACKAGE","Packed")]
counts={"CUT":[12,6,4,3,5,6,4,2],"PRIME":[9,7,5,4,4,5,6,3],"PAINT":[8,6,6,3,4,5,5,4],"PACKAGE":[8,5,6,4,3,4,6,5]}
cols=[]
for di,(dn,dd) in enumerate(weeks[0]+weeks[1]):
  blocks=[]
  for st,word in steps:
    n=counts[st][di]; rows=[]
    pick=random.sample(names,n)
    for i in range(n):
      d=random.choice([1,1,2,2,3,4,6,8,12]); p=d+random.choice([0,0,1,2,d//2])
      x = 0 if di>0 else random.choice([0,d,d//2,0,d])
      rows.append((pick[i],p,d,x,random.choice(colours)))
    rows.sort(key=lambda r:r[4])
    P=sum(r[1] for r in rows);D=sum(r[2] for r in rows);X=sum(r[3] for r in rows)
    MAX=8; shown=rows[:MAX]; more=len(rows)-MAX
    h=''.join(f'<div class="r {"full" if x==d else "part" if x else ""}"><span class="sw sw-{c.split()[0].lower()}"></span><b>{nm}</b><span class="p">{p}</span><span class="s">{x}/{d}</span></div>' for nm,p,d,x,c in shown)
    if more>0: h+=f'<div class="more">+ {more} more orders, {sum(r[1] for r in rows[MAX:])} panels</div>'
    blocks.append(f'<div class="blk"><div class="bh"><span class="st">{st}</span><span class="tt"><b>{P}</b> pnl · <b>{D}</b> drs · {n} ord</span></div><div class="bar"><i style="width:{100*X/max(D,1):.0f}%"></i></div>{h}</div>')
  cols.append(f'<section class="{"today" if di==0 else ""}"><h2>{dn} <span>{dd}</span>{"<em>TODAY</em>" if di==0 else ""}</h2><div class="g">{"".join(blocks)}</div></section>')
css='''*{box-sizing:border-box;margin:0}body{width:1920px;height:1080px;background:#F4F3F1;font-family:"Segoe UI",Inter,Helvetica,Arial,sans-serif;color:#17171A;padding:18px 22px}
.top{display:flex;align-items:center;justify-content:space-between;margin-bottom:12px}.top h1{font-size:32px}.top h1 span{color:#C80000}
.wk{font-size:24px;font-weight:600;color:#3a3a40}.live{display:flex;align-items:center;gap:10px;font-size:18px;color:#4b4b52}.dot{width:13px;height:13px;border-radius:50%;background:#2F9E44;box-shadow:0 0 0 5px #2F9E4433}.clock{font-size:32px;font-weight:700;margin-left:16px;color:#17171A}
main{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:8px 12px;height:1000px;grid-template-rows:auto 1fr auto 1fr} .wl{grid-column:1/-1;font-size:17px;font-weight:700;letter-spacing:1.5px;color:#6E6E76;text-transform:uppercase;margin:0} .g{display:grid;grid-template-columns:1fr 1fr;grid-template-rows:1fr 1fr;flex:1} .bh{white-space:nowrap;gap:6px} .g .blk:nth-child(odd){border-right:1px solid #E2E2E6}
section{background:#fff;border-radius:12px;overflow:hidden;box-shadow:0 1px 0 #E2E2E6,0 3px 10px #0000000d;display:flex;flex-direction:column}
section.today{outline:4px solid #C80000}
h2{font-size:20px;padding:5px 12px;background:#17171A;color:#fff;display:flex;align-items:baseline;gap:10px}h2 span{font-weight:500;color:#cfcfd4}h2 em{margin-left:auto;font-style:normal;font-size:14px;background:#C80000;padding:2px 9px;border-radius:10px;letter-spacing:1px}
.blk{padding:4px 10px 3px;border-bottom:1px solid #E2E2E6;overflow:hidden}
.bh{display:flex;justify-content:space-between;align-items:baseline}.st{font-weight:800;font-size:14px;letter-spacing:1.5px;color:#C80000}.tt{font-size:12px;color:#55555c}.tt b{color:#17171A;font-size:14px}
.bar{height:5px;background:#EFEFF2;border-radius:3px;margin:3px 0 4px;overflow:hidden}.bar i{display:block;height:100%;background:#2F9E44}
.r{display:grid;grid-template-columns:10px minmax(0,1fr) 24px 40px;gap:5px;align-items:center;font-size:14px;line-height:20px}
.r b{font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.p{text-align:right;font-weight:700}.s{text-align:center;font-size:12px;font-weight:700;border-radius:9px;background:#F1F1F3;color:#7a7a82}
.part .s{background:#FFF4D6;color:#8A5A00}.full .s{background:#E3F4E6;color:#1F6E31}.full b{color:#1F6E31}
.sw{width:11px;height:11px;border-radius:3px;border:1px solid #c9c9cf}.sw-extra{background:#FAFAF7}.sw-pure{background:#EDEDE6}.sw-alabaster{background:#E6DcC6}.sw-custom{background:#8C8F8A}
.more{font-size:12px;color:#8a8a92;font-style:italic;padding-top:1px}'''
page=f'<!doctype html><html><head><meta charset="utf-8"><style>{css}</style></head><body><div class="top"><h1><span>GIDC</span> Production Schedule</h1><div class="wk">December 14 to 24, 2026</div><div class="live"><span class="dot"></span>Live · last change 10:41 AM<span class="clock">10:42</span></div></div><main><div class="wl">This week</div>{"".join(cols[:4])}<div class="wl">Next week</div>{"".join(cols[4:])}</main></body></html>'
open('two.html','w').write(page)
