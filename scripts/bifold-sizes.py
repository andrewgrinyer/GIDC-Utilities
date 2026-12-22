"""Rebuilds the BIFOLD_SIZES table in measurement-app/index.html from
Andrew's sheet "GIDC Bifold Sizes by Brand and Style" (tab "Bifold sizes").

    python3 -I scripts/bifold-sizes.py "path/to/GIDC Bifold Sizes by Brand and Style.xlsx"

Prints the table; paste it over the one between the BIFOLD_SIZES markers
(or pass --write to replace it in place). Reads only; the sheet is not changed.
"""
import sys, re, os
import openpyxl

COLS = [16, 18, 22, 24, 26, 28, 30, 32, 34, 36, 48, 60, 64, 72]

def table(path):
    ws = openpyxl.load_workbook(path, data_only=True)['Bifold sizes']
    rows = list(ws.iter_rows(values_only=True))
    head = [str(h or '').strip() for h in rows[0]]
    at = {w: head.index(str(w) + '"') for w in COLS}
    out = []
    for r in rows[1:]:
        if not r[0]:
            continue
        brand, style, finish, height = (str(r[i]).strip() for i in range(4))
        marks = ','.join(str(r[at[w]] or '').strip() for w in COLS)
        conf = str(r[head.index('GIDC confirmed')] or '').strip()
        if conf:
            sys.exit('Row ' + style + ' has a GIDC confirmed entry: ask Andrew how to apply it first')
        out.append("  '%s|%s|%s|%s': '%s'," % (brand, style, finish, height, marks))
    return '\n'.join(out)

if __name__ == '__main__':
    t = table(sys.argv[1])
    if '--write' in sys.argv:
        f = os.path.join(os.path.dirname(__file__), '..', 'measurement-app', 'index.html')
        s = open(f, encoding='utf-8').read()
        s, n = re.subn(r"(// BIFOLD_SIZES start\n).*?(// BIFOLD_SIZES end)", lambda m: m.group(1) + t + '\n' + m.group(2), s, flags=re.S)
        if n != 1:
            sys.exit('markers not found')
        open(f, 'w', encoding='utf-8').write(s)
    else:
        print(t)
