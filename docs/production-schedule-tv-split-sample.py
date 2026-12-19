import random
random.seed(7)
names=["McMurray, Jan","Harrison, Paul","SFD Major Moore, 17547","SFD Gomez, 8336","SFD Koppenwallner, 8880","CIN Whitehouse, 5531","CIN Ault, 3036","CIN Ramji, 6851","SFD Sukienik, 3460","Cavalcanti, Roberta","CIN Morton, 6558","CIN Schultz, 309","Baker, Michelle","Coyne, Susan","Sampagna, Nicole","Somer, Lucy","SFD Rudolph, 188","CIN Staubach, 713","CIN Kovah, 2751","SFD Scheiringer, 17555","SFD Abraham, 6938","SFD Harman, 3788","SFD Pogrebinski, 300","CDC Strassburger, 4125","CDC Fenwick, 1132","PIT Disanti, 837","Nantais, Nicole","CIN York, 870","Campagnolo, Katie","Sanders, Gerald"]
retail=["McMurray, Jan","Harrison, Paul","Cavalcanti, Roberta","Baker, Michelle","Coyne, Susan","Sampagna, Nicole","Somer, Lucy","Nantais, Nicole","Campagnolo, Katie","Sanders, Gerald","Patel, Ravi","Nguyen, Linh","O'Brien, Kate","Fraser, Doug","Silva, Ana","Kowalski, Mark"]
cities=["Mississauga","Oakville","Toronto","Brampton","Burlington","Milton","Etobicoke","Vaughan"]
colours=["Extra White","Extra White","Extra White","Pure White","Pure White","Alabaster","Custom"]
weeks=[[("Mon","Dec 14"),("Tue","Dec 15"),("Wed","Dec 16"),("Thu","Dec 17")],[("Mon","Dec 21"),("Tue","Dec 22"),("Wed","Dec 23"),("Thu","Dec 24")]]
steps=[("CUT","Cut"),("PRIME","Primed"),("PAINT","Painted"),("PACKAGE","Packed")]
counts={"CUT":[12,6,4,3,5,6,4,2],"PRIME":[9,7,5,4,4,5,6,3],"PAINT":[8,6,6,3,4,5,5,4],"PACKAGE":[11,5,6,4,3,4,6,5]}
MAX=999
def day(di,dn,dd):
  blocks=[]
  for st,word in steps:
    n=counts[st][di]; rows=[]; pick=random.sample(names,n)
    for i in range(n):
      d=random.choice([1,1,2,2,3,4,6,8,12]); p=d+random.choice([0,0,1,2,d//2])
      x = 0 if di>0 else random.choice([0,d,d//2,0,d])
      rows.append((pick[i],p,d,x,random.choice(colours)))
    rows.sort(key=lambda r:r[4])
    P=sum(r[1] for r in rows);D=sum(r[2] for r in rows);X=sum(r[3] for r in rows)
    h=''.join(f'<div class="r {"full" if x==d else "part" if x else ""}"><span class="sw sw-{c.split()[0].lower()}"></span><b>{nm}</b><span class="p">{p}</span><span class="s">{x}/{d}</span></div>' for nm,p,d,x,c in rows[:MAX])
    if n>MAX: h+=f'<div class="more">+ {n-MAX} more, {sum(r[1] for r in rows[MAX:])} panels</div>'
    blocks.append(f'<div class="blk" style="flex-grow:{n+2}"><div class="bh"><span class="st">{st}</span><span class="tt"><b>{P}</b> pnl · <b>{D}</b> drs · {n} ord</span></div><div class="bar"><i style="width:{100*X/max(D,1):.0f}%"></i></div>{h}</div>')
  return f'<section class="{"today" if di==0 else ""}"><h2>{dn} <span>{dd}</span>{"<em>TODAY</em>" if di==0 else ""}</h2>{"".join(blocks)}</section>'
alld=weeks[0]+weeks[1]
left='<div class="wl">This Week</div>'+''.join(day(i,*alld[i]) for i in range(4))+'<div class="wl">Next Week</div>'+''.join(day(i,*alld[i]) for i in range(4,8))
trucks=["GMC 1","GMC 2","Ford","Muffin"]
idays=[("Mon","Dec 14"),("Tue","Dec 15"),("Wed","Dec 16"),("Thu","Dec 17"),("Fri","Dec 18"),("Mon","Dec 21"),("Tue","Dec 22"),("Wed","Dec 23")]
times=["8:00 AM","8:30 AM","10:30 AM","11:00 AM","12:30 PM","1:00 PM","2:30 PM","3:00 PM"]
cells=['<div class="ih"></div>']+[f'<div class="ih">{t}</div>' for t in trucks]
for i,(dn,dd) in enumerate(idays):
  cells.append(f'<div class="idy {"today" if i==0 else ""}"><b>{dn}</b><span>{dd}</span></div>')
  for t in trucks:
    k=random.choice([0,1,1,2,2,2,3]); ts=sorted(random.sample(range(len(times)),k))
    jobs=''.join(f'<div class="job {"done" if i==0 and j==0 else ""}"><span class="tm">{times[x]}</span><b>{random.choice(retail)}</b><i>{random.choice(cities)} · {random.choice([2,3,4,5,6,8,10,12])} doors</i></div>' for j,x in enumerate(ts))
    cells.append(f'<div class="ic {"today" if i==0 else ""}">{jobs or "<em>No installs</em>"}</div>')
right=f'<div class="ins"><div class="ititle"><span>INSTALLATION</span><em>by truck</em></div><div class="igrid">{"".join(cells)}</div></div>'
css='''*{box-sizing:border-box;margin:0}body{width:1920px;height:1080px;overflow:hidden;background:#F4F3F1;font-family:"Segoe UI",Inter,Helvetica,Arial,sans-serif;color:#17171A;padding:14px 18px}
.top{display:flex;align-items:center;justify-content:space-between;margin-bottom:8px}.brand{display:flex;align-items:center;gap:18px}.brand img{height:46px}.top h1{font-size:26px;border-left:2px solid #d6d6db;padding-left:18px;color:#2a2a2f}.top h1 span{color:#C80000}
.live{display:flex;align-items:center;gap:9px;font-size:16px;color:#4b4b52}.dot{width:11px;height:11px;border-radius:50%;background:#2F9E44;box-shadow:0 0 0 4px #2F9E4433}.clock{font-size:28px;font-weight:700;margin-left:14px;color:#17171A}
.wrap{display:grid;grid-template-columns:1.25fr 1fr;gap:16px;height:990px;min-height:0}.wrap>*{min-height:0}
.prod{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));grid-template-rows:auto minmax(0,1fr) auto minmax(0,1fr);gap:5px 8px;min-height:0}
.wl{grid-column:1/-1;font-size:13px;font-weight:800;letter-spacing:1.5px;color:#6E6E76;text-transform:uppercase}
section{background:#fff;border-radius:9px;overflow:hidden;box-shadow:0 1px 0 #E2E2E6,0 2px 8px #0000000d;display:flex;flex-direction:column}
section.today{outline:3px solid #C80000}
h2{font-size:15px;padding:4px 9px;background:#17171A;color:#fff;display:flex;align-items:baseline;gap:6px}h2 span{font-weight:500;color:#cfcfd4}h2 em{margin-left:auto;font-style:normal;font-size:10px;background:#C80000;padding:1px 7px;border-radius:8px;letter-spacing:1px}
.blk{flex:1 1 0;min-height:0;padding:3px 8px 2px;border-bottom:1px solid #E2E2E6;overflow:hidden}
.bh{display:flex;justify-content:space-between;align-items:baseline;white-space:nowrap;gap:4px;font-size:max(11px,calc(var(--f,13px)*.95))}.st{font-weight:800;font-size:11.5px;letter-spacing:1px;color:#C80000}.tt{font-size:10.5px;color:#55555c}.tt b{color:#17171A;font-size:11.5px}
.bar{height:3px;background:#EFEFF2;border-radius:2px;margin:2px 0 2px;overflow:hidden}.bar i{display:block;height:100%;background:#2F9E44}
.r{display:grid;grid-template-columns:8px minmax(0,1fr) 20px 32px;gap:4px;align-items:center;font-size:var(--f,13px);line-height:1.38}
.r b{font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.p{text-align:right;font-weight:700}.s{text-align:center;font-size:.85em;font-weight:700;border-radius:7px;background:#F1F1F3;color:#7a7a82}
.part .s{background:#FFF4D6;color:#8A5A00}.full .s{background:#E3F4E6;color:#1F6E31}.full b{color:#1F6E31}
.sw{width:8px;height:8px;border-radius:2px;border:1px solid #c9c9cf}.sw-extra{background:#FAFAF7}.sw-pure{background:#EDEDE6}.sw-alabaster{background:#E6DcC6}.sw-custom{background:#8C8F8A}
.more{font-size:10px;color:#8a8a92;font-style:italic}
.ins{background:#fff;border-radius:9px;box-shadow:0 1px 0 #E2E2E6,0 2px 8px #0000000d;display:flex;flex-direction:column;overflow:hidden}
.ititle{background:#17171A;color:#fff;padding:6px 12px;display:flex;align-items:baseline;gap:10px}.ititle span{font-weight:800;letter-spacing:2px;font-size:17px}.ititle em{font-style:normal;color:#cfcfd4;font-size:14px}
.igrid{flex:1;display:grid;grid-template-columns:70px repeat(4,minmax(0,1fr));grid-template-rows:28px repeat(8,minmax(0,1fr));min-height:0}
.ih{font-weight:800;font-size:15px;letter-spacing:1px;text-transform:uppercase;color:#C80000;padding:5px 10px;border-bottom:2px solid #17171A;border-left:1px solid #E2E2E6}
.idy{padding:6px 8px;border-bottom:1px solid #E2E2E6;background:#F6F6F7}.idy b{display:block;font-size:15px}.idy span{font-size:12px;color:#6E6E76}
.idy.today{background:#C80000;color:#fff}.idy.today span{color:#fde}
.ic{padding:4px 8px;border-bottom:1px solid #E2E2E6;border-left:1px solid #E2E2E6;overflow:hidden}.ic.today{background:#FFF8F8}
.ic em{font-size:11px;color:#b0b0b6}
.job{display:grid;grid-template-columns:58px minmax(0,1fr);column-gap:6px;font-size:12.5px;line-height:15px;margin-bottom:3px}.job .tm{grid-row:span 2;font-weight:700;color:#4b4b52;font-size:11.5px}.job b{font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.job i{font-style:normal;color:#8a8a92;font-size:11px}
.job.done b{color:#1F6E31}'''
FIT='''<script>
// Every order must show. Each week row gets height in proportion to its
// busiest day, each step in proportion to its orders, then each day's text
// shrinks on its own until nothing in that day is cut off.
const prod=document.querySelector('.prod');
const secs=[...prod.querySelectorAll('section')];
const rowsOf=s=>s.querySelectorAll('.r').length+s.querySelectorAll('.blk').length*2.2;
const w1=Math.max(...secs.slice(0,4).map(rowsOf)), w2=Math.max(...secs.slice(4).map(rowsOf));
prod.style.gridTemplateRows=`auto minmax(0,${w1}fr) auto minmax(0,${w2}fr)`;
for(const sec of secs){
  const blks=[...sec.querySelectorAll('.blk')];
  const over=()=>blks.some(b=>b.scrollHeight>b.clientHeight+1);
  let f=17; sec.style.setProperty('--f',f+'px');
  while(over()&&f>6){f-=0.25;sec.style.setProperty('--f',f+'px')}
  sec.dataset.fit=f;
}
// then one size per week so the four days read evenly
for(const wk of [secs.slice(0,4),secs.slice(4)]){
  const m=Math.min(...wk.map(x=>+x.dataset.fit));
  wk.forEach(x=>x.style.setProperty('--f',m+'px'));
}
</script>'''
page=f'<!doctype html><html><head><meta charset="utf-8"><style>{css}</style></head><body><div class="top"><div class="brand"><img src="logo.png"><h1>Production and Installation</h1></div><div class="live"><span class="dot"></span>Live · last change 10:41 AM<span class="clock">10:42</span></div></div><div class="wrap"><div class="prod">{left}</div>{right}</div>{FIT}</body></html>'
open('split.html','w').write(page)
