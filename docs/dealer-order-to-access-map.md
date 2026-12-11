# Dealer Order Straight Into Access: The Map

Draft 1, 11 Dec 2026. Nothing is built. This is what would be written where, for Andrew to check before anything touches Access.

## The Idea In One Paragraph

Today an admin opens the order on the dealer portal, downloads the Excel order form, makes the customer in Access by hand, marks it sold, and uploads the Excel into the order. The new way: an admin presses **Write To Access** on the order in the dealer portal. The portal cannot reach Access itself (Access lives on SVR-GDDC inside the office), so the press puts the order in a queue in Supabase. A new scheduled task on SVR-GDDC, the same kind as the dealer sync, picks it up within a couple of minutes, writes the customer, the order and the doors into Grinyer_be.accdb in one go (all or nothing), and sends the new Order Number back to the portal, so the order is linked straight away.

## Two Kinds Of Order (Andrew, 11 Dec)

- **Outside dealer orders** (SFD, CIN, CDC, PIT): Access has nothing yet, so the button writes all three parts below: the customer, the order and the doors.
- **Grinyer orders** (sold jobs from the Quotation Utility): the customer and the job are already in Access, with no doors. Parts 1 and 2 are skipped. The button writes only the doors (Part 3) into that existing job, found through the Access link the job already carries. If that job already has any door lines, it stops and asks rather than add a second set.

## The Rule That Keeps It Safe

**The doors must land in Access exactly as the Excel upload puts them there today, value for value.** The upload already says which table and column each value goes to (rows 2 and 36 of the UploadTemplate sheet), and the portal already works out every number for it (fillUploadDb). The writer uses that same code, so there is one source of truth and the UploadTemplate and Pricing Sheet do not change.

---

## Part 1. The Customer (Access: Estimates)

What the office types by hand today when it makes the customer.

| Access column | What goes in | From the portal | Sure? |
|---|---|---|---|
| EstimateID | new number, Access gives it | | Autonumber, probe confirms |
| LastName | Dealer ID, a space, customer last name. Example "SFD Cortes". This is the shape the hourly dealer sync looks for | Dealer ID box + last word of Customer box | Yes, the sync depends on it |
| FirstName | Street number, the shape most dealer orders have in Access today | from Customer Address | **Question 1** |
| Address1 | Customer address | Customer Address box | Yes |
| City | City | City box | Yes |
| PhoneNumbers | Phone | **the portal order has no customer phone today** | **Question 2** |
| EmailAddresses | left empty | | **Question 2** |
| EstimateStatusID | Sold | | Probe shows the number |
| SaleTypeID | the dealer sale type | | Probe copies it from recent dealer orders |
| SalesAssociateID | whoever the office puts on dealer orders | | **Question 3** |
| DateTimeCreated | the moment of the write | | Yes |
| MeasureDate, ShowroomBookedDate | left empty | | Probe shows what dealer orders have |
| Price | **Question 4** | order total | **Question 4** |
| OrderID | the new order below | | Yes |
| any other column | copied from what the last dealer orders have, never guessed | | Probe |

## Part 2. The Order (Access: Orders)

What happens when the office marks the estimate sold.

| Access column | What goes in | Sure? |
|---|---|---|
| OrderID | new number, Access gives it | Autonumber, probe confirms |
| OrderNo | the next job number. Estimate numbers and job numbers share one range, so this must be taken the same way Access takes it | **Question 5** |
| EstimateID | the estimate above | Yes |
| DealerID | the dealer (South Florida, Cincinnati, Closet Design, Pittsburgh) | Probe shows if the office fills it |
| OrderStatusID | the status a new dealer order starts at | Probe |
| SalesDate | the day of the write | Yes |
| SalesAssociateSoldID | as Question 3 | |
| ProductsSelected and ProductsSelectedDetails | the product rows and the production date rows (Packaging Date and so on) that a sold order gets. The dealer sync reads Packaging Date from here, so these must exist exactly as Access makes them | **Question 6** |

## Part 3. The Doors (Access: DoorOrders, one row per order form line)

Straight from the upload block (UploadTemplate rows 37 onward). Every value is what the portal already puts in the Excel today.

| Access column | Value | Worked out from |
|---|---|---|
| OrderID | the new order | |
| DoorOpeningNumber | the locked door number | r.opening. **Door numbers are never changed** |
| DoorLocation | Location | r.location |
| DoorQuantity | Qty | r.qty |
| DoorCore | Core | product type, Data sheet column E |
| DoorOrderThickness | Thickness | product type, Data sheet column F |
| DoorOrderStatusID | 1 | always |
| DoorProductionStatusID | 1 for product 1, 15 for products 2 and 3, else 0 | product type id |
| DoorTypeID | door type number | Data sheet H to J, with the swing aliases |
| DoorMagCatch | 1 when door type 7 | |
| DoorAstragal | 1 when door type 8 | |
| DoorFlushBolt | 1 when door type 8 | |
| DoorBarnTrack | 1 when door type 5 | |
| DoorRollerSetNumber | Qty when product 1 and door type 4 | |
| DoorCutOnRouter | 1 when door type 1, 2, 7 or 8 | |
| DoorBoreHandleHole | 1 when door type 1 | |
| DoorProductTypeID | product type id | Door Styles sheet |
| DoorJamb | 1 on pre hung | |
| DoorJambThickness | jamb width as typed, on pre hung | r.jambW |
| DoorRouterStop | 0 | |
| DoorOpeningHeight | Height | r.height |
| DoorReRail | 1 when Yes | r.reRail |
| DoorOpeningWidth | Width, times the number of leaves on doubles, exactly as the upload does today | r.width |
| DoorReStile | 1 when Yes | r.reStile |
| DoorHandleTypeID, DoorHandleID, DoorTrimStyleID, DoorHandleStyleID, DoorHandleFinishID | 0, handles are not ordered on the portal | |
| DoorPaintColourID | paint colour number | def_DoorColours |
| DoorOrderID | new number, Access gives it | |

**Access: DoorOrderPanels.** The upload sends two values here for each line: DoorStyleID (style number) and DoorModel. How many panel rows a line gets (one per line, or one per leaf) is **Question 7**.

**Columns the upload does not send.** DoorOrders also has columns such as DoorHingeQuantity, DoorValanceLength, DoorFingerPullNumber, DoorFloorGuideNumber and DoorBumpStops. Either the upload button works them out, or the office types them afterwards. **Question 8.**

**Lines the order does not use.** The Excel carries 26 lines and fills the unused ones with zeros. The writer writes only real doors, never blank lines. **Question 9** confirms that is what Access keeps today.

---

## How It Would Work, Step By Step

1. Admin opens the order in the portal and presses **Write To Access**. Admins only.
2. The portal shows the whole map for that one order first: the customer, the order and every door line with every value that will be written. Nothing goes until the admin presses **Yes, Write It**.
3. The order goes into a queue in Supabase.
4. The task on SVR-GDDC picks it up, checks it again, and writes everything inside one transaction: if any single row fails, nothing at all is written.
5. It sends back the new EstimateID, OrderID and OrderNo. The portal links the order and shows "Written to Access, Job 5123".
6. Every row it wrote is logged by its ID, so one order can be taken back out cleanly.

## The Guards

- **Never twice.** An order already linked to Access, or already written, cannot be written again. A customer in Access with the same dealer tag, last name and address stops the write and asks.
- **A door with no number, or a style, colour or door type that turns into 0, stops the write.** Today the Excel quietly sends a 0 (the 4 Panel Ture Shaker case); here it refuses and names the line.
- **Admins only**, through a helper, as everything else.
- **No change to the Excel.** The Download The Order Form button stays exactly as it is, as the fallback.
- **The task only ever adds new rows.** It never changes or deletes an existing Access row.

## How We Prove It Before The First Real One

1. **Probe (read only).** Shows exactly which columns the office and the upload fill on the last three dealer orders, and every column's rules. Zip attached.
2. **Practice on a copy.** Take an order that was already done the old way. The writer writes it into a COPY of Grinyer_be.accdb. We compare every column of every row with what the old way produced. Zero differences before going further.
3. **Preview on the live database.** The task prints exactly what it would write and writes nothing.
4. **The first real one, together.** A backup copy of Grinyer_be.accdb is taken first, then one order is written while you watch, and you open it in Access and check it.

---

## Questions For Andrew

1. **First name.** For a dealer customer, what does the office type in First Name? Most dealer orders in Access have the street number there. Should the writer do the same?
2. **Phone.** The portal order has no customer phone box today, only Customer, Dealer ID, Address and City. Do you want a Customer Phone box added to the order (and email?), or should the dealer's own phone go in?
3. **Sales associate.** Which person goes on a dealer order as the sales associate (and sold by)?
4. **Price.** Does the office type a price on a dealer estimate or order today? If yes, is it the portal's order total?
5. **Job number.** When the office marks an estimate sold, does Access give the next job number by itself, or does someone type it? The writer must take it the same way so two jobs never share a number.
6. **What else marking sold creates.** When you mark an estimate sold in Access, does the front end also make the product rows and production date rows (ProductsSelected), status history, or anything else? If the front end has a "Sold" button with code behind it, the writer has to repeat every step of it.
7. **Panels.** How many DoorOrderPanels rows does one line get after an upload, one per line or one per door?
8. **Hinges, valance, finger pulls, floor guides, bump stops.** After the upload, are these filled in by the upload button, or typed by the office?
9. **Blank lines.** After an upload, does Access keep the empty Excel lines as zero rows, or drop them?
10. **Grinyer orders.** Answered 11 Dec: the customer and job are already in Access, so only the doors are written into the existing job.
11. **Split orders.** Part 2 of a split order needs its own Access job today. Should the button make it as a new customer named "SFD Cortes Part 2", or attach it to the first job?
12. **The Access front end.** Where is the front end file the office opens, and may I read its upload code (a copy, opened read only)? That code answers Questions 6 to 9 for certain.
13. **Lettered doors.** A door numbered 12A (a split inside an opening) cannot go in DoorOpeningNumber if that column only takes numbers, and today the Excel quietly sends the line position instead, which breaks the rule that door numbers never change. How does the office enter a 12A in Access today?
14. **Quick or hourly.** Should the task check the queue every 2 minutes (written almost at once), or is hourly with the dealer sync enough?

## What Is Written Where In The Code (For Later)

- Portal: new admin button and preview on the order view, reusing fillUploadDb so the numbers come from one place.
- Supabase: sql/access-write.sql (queue table, admin only helper, log of written IDs), safe to run twice. Edge function pairs with the server task using the existing GIDC_KPI_KEY, so no new secret.
- Server: gidc-access-write.ps1 with Preview and Write modes, one zip with a .bat, numbered steps, scheduled task like the dealer sync.
