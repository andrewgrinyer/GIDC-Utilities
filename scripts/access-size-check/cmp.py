import csv,json,collections
csv.field_size_limit(10**9)
acc=collections.defaultdict(list)
for d in csv.DictReader(open('/mnt/user-data/uploads/899062fc-access-door-lines.csv')): acc[d["OrderID"]].append(d)
pan=collections.defaultdict(list)
for p in csv.DictReader(open('/mnt/user-data/uploads/e5eccb00-access-door-panels.csv')): pan[p["DoorOrderID"]].append(p)
calc=json.load(open('portal-calc.json'))
M={"D":"DoorQuantity","E":"DoorCore","F":"DoorOrderThickness","I":"DoorTypeID","J":"DoorMagCatch","K":"DoorAstragal","L":"DoorFlushBolt","M":"DoorBarnTrack","N":"DoorRollerSetNumber","O":"DoorCutOnRouter","P":"DoorBoreHandleHole","R":"DoorProductTypeID","T":"DoorJamb","W":"DoorOpeningHeight","X":"DoorReRail","Y":"DoorOpeningWidth","Z":"DoorReStile","AF":"DoorPaintColourID","C":"DoorLocation"}
def norm(v):
    s=str(v).strip()
    if s in("True",):return "1"
    if s in("False",):return "0"
    try:
        f=float(s); return ("%g"%round(f,4))
    except: return s.lower().replace('"','').replace(' ','')
diff=collections.Counter(); ex=collections.defaultdict(list); total=0; matched=0; nomatch=0
orders=set(c["oid"] for c in calc if c["oid"] in acc)
for c in calc:
    if c["oid"] not in acc: continue
    total+=1
    cand=[d for d in acc[c["oid"]] if d["DoorOpeningNumber"]==str(c["f"]["B"])]
    if not cand: nomatch+=1; ex["no Access line with this door number"].append((c["oid"],c["f"]["B"],c["doorType"])); continue
    d=cand[0]; matched+=1
    for k,col in M.items():
        a,b=norm(c["f"][k]),norm(d[col])
        if a!=b:
            diff[col]+=1; ex[col].append((c["oid"],c["f"]["B"],c["doorType"],"portal",c["f"][k],"access",d[col]))
    ps=pan.get(d["DoorOrderID"],[])
    if ps and norm(c["f"]["Q"])!=norm(ps[0]["DoorStyleID"]):
        diff["DoorStyleID"]+=1; ex["DoorStyleID"].append((c["oid"],c["f"]["B"],c["doorType"],c["f"]["Q"],ps[0]["DoorStyleID"]))
print("orders compared",len(orders),"portal lines",total,"matched by door number",matched,"no match",nomatch)
for k,v in diff.most_common(): print(f"{k}: {v} lines differ")
json.dump(ex,open('ex.json','w'),default=str)
for k in ex:
    print("==",k); [print("  ",e) for e in ex[k][:6]]
