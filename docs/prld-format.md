# Proliner PRLD files (worked out 18 Dec 2026)

Andrew, 17 Dec 2026: the newer Proliner on the GIDC Options 5.0 library only imports and
exports PRLD, while everything we built reads and writes Proliner XML. Converter:
`tools-site/prld/` (page at tools.gidc.ca/prld/, library `prld-codec.js` + `prld-convert.js`),
command line `scripts/prld-convert.js`, tests `tests/prld-convert.js` and `tests/prld-page.js`,
real pairs in `tests/fixtures/prld/`. Only swing doors, single and double (Andrew 18 Dec:
only swings get measurements).

## The file
- Blocks, each `5F 3B A6 D2 BC A6 7F 33`, `01 00 01 00 01`, then a zlib stream (level 6).
  Block 0 is the project summary (ProjectSumary: name, then each opening's name, state, time).
  Block 1 is the whole project.
- Each block is Prodim's own object stream, big endian:
  - `02 i16 len name` declares a class (index = order declared); `02 FF80 u16` = array of class;
    `02 <negative>` = built in type: -1 bool (1 byte), -3 byte, -4 int16, -5 int32,
    -6 int64 (unix seconds), -8 double, -10 string (u32 string id).
  - `03 u16 len` schema: u16 class, `01 00`, u16 field count [u16 type class, u8 len, name],
    u16 link count [same]. Fields are alphabetical. Sent once, before the first object of a class.
  - `04 u16 class` new object, `05 u16 class u32 n` new array, `06 u16 len text` new string.
    Objects, arrays and strings are numbered from 1 in the order they appear, each on its own count.
  - `07 u16 len` an object's values in schema order (links and strings as ids, 0 = none).
    `08 u16 len` an array's items. `01` ends the block.
  - Objects are written breadth first; arrays wait until no object is waiting.
- Reading then writing gives every fixture back byte for byte (uncompressed).

## What is in a door (OpeningInterior, OpeningInteriorDbl)
- Sizes are millimetres (XML inches = mm / 25.4, four places). Handing 0 Left 1 Right, Swing
  0 Inside 1 Outside, Position (ProlinerPosition) 0 Outside 1 Inside, HingeSide 0 Left 1 Right.
  Double: ActiveSide, DoubleType 2 = Symmetrical (XML Split then 0.0000), Locks.Type3 = PassiveType.
- Model.Layer.List: ActiveOpening, PassiveOpening, Panel, ActiveHinges, PassiveHinges, Locks,
  and on the newer software ActiveReference, PassiveReference (blank centre). Each outline is a
  MsrPoly with an AWOld_Contour of lines (P1 to P2, bPar = length so far), plus the raw laser
  points (PtList) which the XML never has.
- The XML is the door seen from where the Proliner stood: when Position differs from Swing the
  XML x is (blank width less x) and the outline runs the other way, starting bottom left.
- MeasurementData DateTime is MsrDateTime in Toronto time. Opening attributes after it
  (BlankDoorWxH_WxH, HingePos, LockPos, or the stock library's Location, ProductionProfile,
  BlankDoor) are Model.AttrLst; project attributes (ProjectNumber, Customer...) are Project.AttrLst.
- DoorDeviation is worked out from the outline: how far each side comes inside the blank
  (largest and smallest), points within 50 mm of an edge belonging to it.

## Machines seen
- 08-10543 (KOPPENWALLER, ARIS, Sept 2026): newer software, Reference layers,
  CustomReferenceHeight and NReferencePointsToMeasure. Templates come from this one.
- 8X-1455 (ALLEN, JAMES, SANDERS): older layout, six layers. 8X-2026 (WHItehouse): stock library.
- No double swing from 08-10543 yet; the template double is SANDERS door 1 given the newer fields.
