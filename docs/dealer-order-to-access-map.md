# Dealer Order Straight Into Access: The Map

Final draft for approval, 11 Dec 2026. Nothing is built. Every value is written in words, using the labels on the Access screens. The Access column name is in the last column for reference only.

## How It Works

1. A Grinyer admin opens the order on the dealer portal and presses **Write To Access**.
2. The portal shows exactly what will be written (and, on a split part, which doors will be taken off the original job). Nothing happens until the admin presses **Yes, Write It**.
3. A small program that runs all the time on SVR-GDDC hears about it within seconds, first copies the whole order down to the server, and only then writes it into Grinyer_be.accdb (the back end only) locally, in one go: all of it or none of it. See Protecting Access From Corruption.
4. The portal is linked to the new job straight away and shows "Written to Access, Job 5292".

**Outside dealer orders** (SFD, CIN, CDC, PIT) get all three parts below. **Grinyer orders** already have their customer and job in Access, so only Part 3 (the doors) is written into that job.

## Protecting Access From Corruption (Andrew, 16 Dec)

Nothing is ever written into Access over the internet. The work is done in two separate steps on SVR-GDDC:

1. **Move.** The program on the server downloads the whole order from Supabase in one piece and saves it as a file in a local folder (C:\GIDC\access-write\incoming). It checks the file is complete (every door line there, a checksum matching what Supabase sent). An incomplete or damaged download is thrown away and fetched again. Access is not touched in this step.
2. **Write.** Only then does it open the database, on the server's own disk by its local path (D:\ServerFolders\GIDC Database\Grinyer_be.accdb, not the network share), and write the order from that local file in one transaction: every row goes in, or none do. No internet connection is open while Access is being written.

Also:
- Before each write, a copy of Grinyer_be.accdb is taken (the last 20 kept), as well as the nightly backup and Datto.
- One order at a time, never two writes at once.
- If Access is busy or locked, the write waits and tries again; it never forces its way in.
- The local order file and a log of every row written are kept, so any order can be traced or taken back out.
- After writing, the program reads the rows back from Access and checks them against the file before it tells the portal "written".

---

## Part 1. Estimate Details (outside dealers only)

| Screen field | What is written | Where it comes from | Access column |
|---|---|---|---|
| Client Name | First name, a space, last name: "2685 SFD Andruczyk" | built from the two below | Clients.ClientName |
| Contact Name, First Name | The street number of the customer's address: "2685" | portal Customer Address | FirstName, ContactFirstName |
| Contact Name, Last Name | Dealer code, a space, customer last name: "SFD Andruczyk" | portal Dealer ID and Customer | LastName, ContactLastName |
| Site Address | The order's house number (the same number as the First Name) in front of the dealer's street: "2685 W State Rd 84". The house number is what the production stickers need | First Name number plus the dealer's street from the dealer's record | Address1 |
| City | The dealer's city | dealer's record | City |
| Province | The dealer's state: FL, OH, IL, PA | dealer's record | Province |
| Intersection, Postal Code | left empty | | |
| Contact Info, Phone Number(s) | The dealer's phone | dealer's record | PhoneNumbers, ContactPhone |
| Contact Info, Email Address(es) | left empty | | |
| Products | Doors ticked | always | ProductsSelected, ProductsSelectedList |
| Sale Type | Deal Doors | always | SaleTypeID 4 |
| Sales Associate | Andrew Grinyer | always | SalesAssociateID 2 |
| Showroom Location | Mississauga | always | LocationID 2 |
| Estimate Status | Sold | always | EstimateStatusID 7 |
| Leg | left empty | | |
| Lead Source | Whole Sale Dealer (Andrew, 19 Dec) | always | LeadSourceID 46 |
| Price Provided | $1.00 | always | Price |
| Created by | Ashley | always | CreatedBy 3 |
| Estimate number | the next number after the highest | Access | EstimateNo |

Behind the screen, the same as a hand made one: one Contact marked Primary and Active, one Address marked Billing and Active, and the product detail rows the office gets today (Templated, Ordered and Hardware Ordered set the same way; Cost of Doors, Hardware, Shipping, Door ETA, Arrival, Cut, Prime, Paint and Packaging dates left blank).

## Part 2. The Job (outside dealers only)

| Field | What is written | Access column |
|---|---|---|
| Job number | the next number after the highest | OrderNo |
| Order status | To Be Ordered | OrderStatusID 4 |
| Sales date | the day it is written | SalesDate |
| Sold by | Andrew Grinyer | SalesAssociateSoldID 2 |
| Deposit taken, Materials ordered, Pre install meeting, Supplier order boxes | No | |
| Install time | 0 | |
| Created by | Ashley | CreatedBy 3 |
| Customer, contact, address | the ones made in Part 1 | ClientID, ContactID, AddressID |

## Part 3. Door Order Specifications (every order, one per door line)

| Screen field | What is written | Where it comes from | Access column |
|---|---|---|---|
| Opening # | the door number, never changed | portal locked door number | DoorOpeningNumber |
| Location | "Bed 1" | portal Location | DoorLocation |
| Door Product Type | Interior Doors | portal style | DoorProductTypeID |
| Door Type | Single Swing, Double Swing Dummy, Double Swing AST, Bifold, Bypass, Barn, Pocket, Premium Bifold, Single Pivot, Double Pivot | portal Door Type | DoorTypeID |
| Quantity of Doors | 1, 2, and 3 or 4 on bypass. A 3 or 4 door bypass gets one panel row per door (A B C or A B C D), each door the stock width that covers the opening when shared out, the overlap split across the joints, and roller sets equal to the doors | portal Qty and the portal's bypass rules | DoorQuantity |
| Opening Width | as the portal Excel sends it today (barn pairs: each half) | portal Width | DoorOpeningWidth |
| Opening Height | as the portal sends it | portal Height | DoorOpeningHeight |
| Door Core / Weight | Hollow Core (HC), Solid Core and so on | portal Product Type | DoorCore |
| Order Slab Thickness | 1 3/8 " or 1 3/4 " | portal Product Type | DoorOrderThickness |
| Order Slab Width and Height | the slab per door, from the portal's sizing rules | portal | DoorOrderWidth, DoorOrderHeight |
| Door Order Status | Ready to Order | always | DoorOrderStatusID 1 |
| Door Production Status | Order Pending | always | DoorProductionStatusID 1 |
| Custom Note | the door's note | **new: a Door Note box on each line of the dealer portal order**, up to 255 characters (what Access holds) | DoorNote |
| Door # and Position | one row per door: singles A; pairs A (Active ticked) and B; bifolds A B on door 1 and C D on door 2 with Pin on A and D | door type and quantity | DoorOrderPanels |
| Style Marketing Name | the style name, "Mercer" | portal Door Style, matched to Access's own style list by name | DoorStyleID |
| Model | the Glissade style number, from the style list (as the Excel sends it today); empty on other doors | portal Door Style | DoorModel |
| Blank (resized) Width and Height | from the portal's sizing rules | portal | DoorResizedWidth, DoorResizedHeight |
| Paint Colour | the colour, matched to Access's own colour list by name | portal Paint Colour | DoorPaintColourID, DoorPaintColourName |
| Jamb, JambThickness | ticked with the jamb width on pre hung, otherwise off and 0 | portal | DoorJamb, DoorJambThickness |
| Router and Stop | ticked when Router and Stop was chosen on that opening in the Quotation Utility; always off on dealer orders | Quotation Utility (the portal copy of the job needs to carry it, it does not yet) | DoorRouterStop |
| ReRail | ticked when required | portal | DoorReRail |
| ReStile | ticked when required, by the portal's rule (see ReStile Rules below) | portal | DoorReStile |
| Cut on Router | ticked on Single Swing and the double swings | door type | DoorCutOnRouter |
| Bore Handle Hole | ticked unless the Proliner file says the lock (handle) type is None | Proliner file, Locks Type | DoorBoreHandleHole |
| Mag Catch | ticked on Double Swing Dummy | door type | DoorMagCatch |
| Astragal, Flush Bolt | ticked on Double Swing AST | door type | DoorAstragal, DoorFlushBolt |
| Hinge Quantity, Hinge Size, Hinge Radius | from the Proliner file on the order, else Final Measure | Proliner file, Final Measure | DoorHingeQuantity, DoorHingeSize, DoorHingeRadius |
| Handle Type, Handle Finish, Handle Style, Handle, Trim Style | from the Quotation Utility job on Grinyer orders; left empty on dealer orders unless the order has them | Quotation Utility | DoorHandleTypeID, DoorHandleFinishID, DoorHandleStyleID, DoorHandleID, DoorTrimStyleID |
| Panel cut, overlap, roller sets, barn track (not on this screen) | from the portal's sizing rules and the door type | portal | DoorPanelCutWidth, DoorPanelCutHeight, DoorOrderOverlap, DoorRollerSetNumber, DoorBarnTrack |
| Bump Stops | ticked when the Final Measure tech said Yes to bump stops on that opening; off on dealer orders unless the order has them | Final Measure (bypass and GDL) | DoorBumpStops |
| Bump Stop Length Left, Bump Stop Length Right | Bypass: each side's measured height less 3/4 " (left height into Left, right height into Right). GDL: the two lengths the tech types, Left into Left and Right into Right (Andrew 19 Dec; Final Measure is being changed to ask for both). Empty when Bump Stops is off | Final Measure | DoorBumpStopLength_L, DoorBumpStopLength_R |
| Valance Length | the measured width at the top of the opening, on bypass | Final Measure | DoorValanceLength |
| Bifold Trim, Top Mini Valance, Barn Ledger Board | Access has no box for these, so the writer adds them to the Custom Note, for example "Bifold Trim L 80 1/4 R 80 1/8, Top Mini Valance". The mini valance already took 3/4 " off the opening height before the sizes were worked out. No new Access fields (Andrew's rule) | Final Measure | DoorNote |
| Door Order Reviewed | ticked | always | DoorReviewed |
| Reviewed By, Reviewed By Date | the admin who pressed Write To Access, and the time | portal login | DoorReviewedBy, DateTimeReviewedBy |

---

## Glissade Doors With A Different Style On Each Panel (Andrew, 14 Dec)

In Access the style is kept per panel (each Door # and Position row has its own Style), but Frame Colour, Insert Type and Insert Colour are kept once per door line. So a Glissade opening whose panels differ cannot be held exactly.

Proposal: one door line, as now. Each panel row gets its own style. Frame Colour, Insert Type and Insert Colour on the line are taken from panel A. For any panel that differs from A, the writer adds it to the Custom Note automatically, for example "Panel C: Black frame, Mirror insert". The preview shows that note before anything is written, so it is never missed. Approved by Andrew 14 Dec as the way to do it until Access is updated to hold frame and insert per panel.

## Openings With Different Door Styles On Each Door (bypass, not Glissade)

The Quotation Utility lets a 2, 3 or 4 door Bypass or GDL ByPass mix door styles (Mix Door Types), with a style and insert picked for each door, A to D. Today only the words "Custom - See Notes" reach the portal order, and the Excel sends style Custom - See Notes (111). The per door picks stay on the Quotation Utility job and never reach the portal.

Proposal, the same way as the approved Glissade rule:
- The portal copy of the job will carry each door's style and insert (A to D). This is a small Quotation Utility change, made in the build, not now.
- One door line, as now. Each Door # and Position row (A, B, C, D) gets its own Style, matched to Access's own list by name, instead of Custom - See Notes.
- Door Product Type, insert and colour on the line are taken from door A. Any door that differs from A is added to the Custom Note automatically, for example "Door B: Shaker, Mirror insert".
- If a style name cannot be matched in Access, the line is refused with a red message, never written as 111 or blank.
- The preview shows each door's style and the note before anything is written.

Dealer orders have no mixed style option in the portal, so this only comes from Grinyer orders.

## ReStile Rules (how the dealer portal decides today)

The portal ticks ReStile itself on every line; nobody types it. It compares the stock blank with the finished door and looks at how much comes off the width:

- **Bifold and Premium Bifold:** blanks come in 24, 30 and 36 only. The finished bifold width is taken up to the next of those. If more than 1 inch comes off one door, ReStile is ticked. A double bifold is judged per door (the opening shared between the doors), so a pair losing an inch each is the same rule.
- **Pivot, Pocket, Barn:** the same 1 inch per door (Andrew, 1 Oct: "1 inch per door, 2 inches for a double set total").
- **Bypass:** never. A bypass panel is always a full stock blank.
- **Swing doors:** the double stile allowance: more than 0.700 off (0.400 on the shaker styles).
- **Stile and rail doors (Plantation and the like):** never ReStile or ReRail.
- ReRail is the same idea on the height: more than 1 inch off the bottom.

## Split Orders

Part 2 of a split gets its own new job in Access (Parts 1 and 2 above), and the doors that moved to it are deleted from the original job. This works for Grinyer orders too. The preview lists every door that will be deleted, and a full copy of each deleted row is kept so it can be put back. This is the only time the writer removes anything.

## The Guards

- An order already written, or already linked to an Access job, cannot be written twice.
- If a style, colour or door type cannot be found in Access's own lists, that line is refused and named. Nothing goes in as 0 the way the Excel does today.
- Admins only.
- The Download The Order Form button stays as it is, as the fallback.
- Only the back end (Grinyer_be.accdb) is written. The Access front end is never touched.

## Fixed Before Grinyer Orders Are Written (from the size check)

1. Double door widths were doubled (a 54 opening went out as 108).
2. "STD White" and "Extra white" were not recognised as colours.
3. A blank style on an older order.

## Decided 19 Dec (Andrew)

* Map approved, build started.
* Site Address = the dealer's street with the order's house number (for the production stickers).
* Dealers can type the Door Note themselves.
* Lead Source = Whole Sale Dealer.
* Cut sizes: Access is right. The portal now matches it (portal 2.33): single bifold width less 1/2", height less 1 1/2"; double bifold and double pivot 3/4" off the whole opening; single pivot 5/8".
* GDL bump stops: two typed lengths, Left and Right.
* Everything is downloaded to the server first; the writing happens locally on the server in one transaction, so a lost connection can never leave Access half written.
* Tests are written into a TEST back end Andrew can open: \\SVR-GDDC\GIDC Database\TEST\Grinyer TEST 2.9.4.accdb (front end 2.9.4, linked to Grinyer_be TEST.accdb).

## How We Prove It Before The First Real One

1. Write an order that was already done the old way into a COPY of Grinyer_be.accdb, and compare every field with what the old way made.
2. Preview on the live database: shows what it would write, writes nothing.
3. A backup copy of Grinyer_be.accdb, then one real order while you watch, and you check it in Access.
