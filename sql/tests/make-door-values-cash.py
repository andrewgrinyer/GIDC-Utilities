import sys, openpyxl, warnings
warnings.filterwarnings('ignore')
wb = openpyxl.load_workbook(sys.argv[1], read_only=True, data_only=True)
ws = wb['Pricing - Cash']
rows = list(ws.iter_rows(values_only=True))
cols = {('6/8','Hollow'):2,('6/8','Solid'):3,('6/8','Bifold'):4,('6/8','1.75'):5,
        ('7/0','Hollow'):6,('7/0','Solid'):7,('7/0','Bifold'):8,('7/0','1.75'):9,
        ('8/0','Hollow'):12,('8/0','Solid'):13,('8/0','Bifold'):14,('8/0','1.75'):15}
vals = []
for r in rows[2:]:
    name = r[0]
    if not name: continue
    for (band, core), c in cols.items():
        v = r[c] if c < len(r) else None
        if isinstance(v, (int, float)) and v >= 20:
            vals.append("  (%s, '%s', '%s', %.2f)" % ("'" + str(name).replace("'", "''") + "'", band, core, v))
print(open(sys.argv[2]).read().replace('__CASH_ROWS__', ',\n'.join(vals)))
