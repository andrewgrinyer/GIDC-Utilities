# Dealer Order Straight Into Access: The Map

Draft 2, 11 Dec 2026, after the first read only probe. Nothing is built. This is what would be written where, for Andrew to check before anything touches Access.

## The Idea In One Paragraph

Today an admin opens the order on the dealer portal, downloads the Excel order form, makes the customer in Access by hand, marks it sold, and uploads the Excel into the order. The new way: an admin presses **Write To Access** on the order in the dealer portal. The portal cannot reach Access itself (Access lives on SVR-GDDC inside the office), so the press puts the order in a queue in Supabase. A new scheduled task on SVR-GDDC, the same kind as the dealer sync, picks it up within a couple of minutes, writes the customer, the order and the doors into Grinyer_be.accdb in one go (all or nothing), and sends the new Order Number back to the portal, so the order is linked straight away.

## Two Kinds Of Order (Andrew, 11 Dec)

- **Outside dealer orders** (SFD, CIN, CDC, PIT): Access has nothing yet, so the button writes all three parts below: the customer, the order and the doors.
- **Grinyer orders** (sold jobs from the Quotation Utility): the customer and the job are already in Access, with no doors. Parts 1 and 2 are skipped. The button writes only the doors (Part 3) into that existing job, found through the Access link the job already carries. If that job already has any door lines, it stops and asks rather than add a second set.

## The Rule That Keeps It Safe

**The doors must land in Access exactly as the Excel upload puts them there today, value for value.** The upload already says which table and column each value goes to (rows 2 and 36 of the UploadTemplate sheet), and the portal already works out every number for it (fillUploadDb). The writer uses that same code, so there is one source of truth and the UploadTemplate and Pricing Sheet do not change.

---

## What The First Probe Found (11 Dec, last 3 dealer orders: CIN, CIN, CDC)

Making a dealer customer by hand and marking it sold writes **eight tables**, not two: Clients, Contacts, Addresses, Estimates, ProductsSelected (with 12 ProductsSelectedDetails rows), ProductsSelectedList and Orders. The upload then writes DoorOrders and one DoorOrderPanels row per line. The writer has to make every one of these, the same way, or Access screens may show the customer half made. Probe 2 reads the Contacts, Addresses and ProductsSelectedList columns and the 12 detail rows.

Grinyer retail orders in Access have **no door lines at all** (all 3 checked had 0), which matches what you said.

## Part 1. The Customer (outside dealers only)

| Table and column | What the office puts there today | What the writer would put |
|---|---|---|
| Clients | one new row, ClientName | same, Probe 2 shows the shape |
| Contacts | one new row for the client | same, Probe 2 |
| Addresses | one new row for the client | same, Probe 2 |
| Estimates.EstimateID | Access gives it | same |
| Estimates.EstimateNo | its own number (10901 on ID 11020) | **Question 5**, Probe 2 shows the pattern |
| Estimates.ClientID, ContactID, AddressID | the three rows above | same |
| Estimates.FirstName | typed, 3 or 4 characters | **Question 1** |
| Estimates.LastName | "CIN Smith" | Dealer ID, a space, customer last name |
| Estimates.PhoneNumbers | always filled, 12 characters | **Question 2**. Probe 2 tells whether it is the dealer's phone |
| Estimates.Address1, City | the customer's | Customer Address and City boxes |
| Estimates.Province | 2 letters (OH, FL, PA) | **new, Question 2b**: the portal has no province box |
| Estimates.EmailAddresses, Address2, PostalCode | empty | empty |
| Estimates.SalesAssociateID | 2 | 2 |
| Estimates.EstimateStatusID | 7 | 7 |
| Estimates.LeadSourceID | 46 | 46 |
| Estimates.SaleTypeID | 4 | 4 |
| Estimates.LocationID | 2 | 2 |
| Estimates.Price | filled | **Question 4** |
| Estimates.CreatedBy | 3 (the person who typed it) | **Question 3** |
| Estimates.MeasureDate, ShowroomBookedDate, LeadTypeID, LegID | empty | empty |
| ProductsSelected | one row, product type 1, Selected yes | same |
| ProductsSelectedDetails | 12 rows, no dates yet | same 12, Probe 2 shows their values |
| ProductsSelectedList | one row | same, Probe 2 |

## Part 2. The Order (outside dealers only)

| Orders column | Today | Writer |
|---|---|---|
| OrderID | Access gives it | same |
| OrderNo | 5291 on ID 5293 | **Question 5** |
| EstimateID, ClientID, ContactID, AddressID | from Part 1 | same |
| SalesDate | the day | the day |
| OrderStatusID | 4 | 4 |
| SalesAssociateSoldID | 2 | 2 |
| DepositTaken, GrossProfit | filled | **Question 4** |
| MaterialsOrdered, PreInstallMeetingRequired, SupplierOrder boxes | No | No |
| InstallTime | 0 | 0 |
| DealerID | 0 (only 197 of 710 dealer orders ever had one) | 0 |
| CreatedBy | 3 | **Question 3** |

## Part 3. The Doors (every order, Grinyer and dealer)

One DoorOrders row per line. The three dealer orders show the upload fills more columns than the Excel sends:

| DoorOrders column | What the upload made | Writer |
|---|---|---|
| OrderID | the job | the job |
| DoorOpeningNumber | door number (a whole number column) | locked door number. **Question 13** for 12A |
| DoorLocation | "Bed 1" | Location |
| DoorProductTypeID, DoorTypeID, DoorCore, DoorOrderThickness | from the Excel | same numbers fillUploadDb works out |
| DoorQuantity | Qty | Qty |
| DoorOpeningWidth, DoorOpeningHeight | 28 x 80 | Width and Height exactly as the Excel |
| DoorOrderWidth, DoorOrderHeight | same as opening on singles | same. Probe 2 shows doubles and bifolds |
| DoorResizedWidth, DoorResizedHeight | same as opening on singles | same. Probe 2 |
| DoorStyleModelList | the style name as text, "Kingston" | style name |
| DoorPaintColourID | number | number |
| DoorPaintColourName | the colour name as text | colour name |
| DoorPanelCutWidth, DoorPanelCutHeight, DoorRollerSetNumber | 0 | 0 (rollers as the Excel on bypass) |
| Yes/No boxes (router, bore, mag catch, astragal, flush bolt, barn, jamb, rerail, restile) | from the Excel | same |
| DoorJambThickness | "0" when no jamb | same |
| Handle columns | 0 | 0 |
| DoorOrderStatusID, DoorProductionStatusID | 1, 1 | same rule as the Excel |
| Hinges, track, valance, floor guides, finger pulls, bump stops, notes | **empty** on all three | empty |
| CreatedBy | 1 (the upload) | 1 |
| DoorReviewed | Yes, by person 3, two minutes after the upload | **Question 8**: I would leave it No, so the office still reviews |

**DoorOrderPanels**, one row per line on these singles: DoorStyleID (46 Kingston, 47 Rasario), DoorNumber 1, DoorPosition "A", DoorModel empty, Active and Pin No. Probe 2 shows what a double, bifold or bypass line gets (**Question 7**).

**From Andrew's screenshot (Door Order Specifications, a Double Swing Dummy, 11 Dec).** Opening 36 x 80, quantity 2, Order Slab Width 18 (opening split across the doors), Blank (resized) Width 18. Two panel rows: Door 1 Position A and Door 2 Position B, both style Mercer, Model empty, Active ticked on A only. Mag Catch ticked, Bore Handle Hole not ticked. Hinge Quantity 2, Hinge Size 3, Hinge Radius 0.625. Handle Finish, Style, Handle and Trim filled (Matte Black, Schlage Residential, Latitude, Standard). Door Order Reviewed ticked by Ashley. So on a multi door line the writer makes one panel row per door (A, B, C...), and the slab width is the opening divided by the doors. Probe 2 confirms this across bifolds and bypass.

**Where the extra fields come from.** Hinges and handles are not on the dealer portal order today. Final Measure records hinge quantity and size on Grinyer orders, so those can be written. **Question 15**: who fills hinges, radius and handles today, and when (at review by Ashley?), and should the writer fill them where the portal knows them?

**Blank lines.** Order 1 has 12 lines and order 3 has 5, so the empty Excel lines are not kept. The writer writes only real doors (Question 9 answered).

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
2. **Phone and province.** Every dealer customer in Access has a phone and a 2 letter province, but the portal order has neither box. Do you want a Customer Phone box added to the order (and email?), or should the dealer's own phone go in?
3. **Who it is made by.** Dealer orders have sales associate 2 and created by 3. Who are 2 and 3 (Probe 2 shows), and should the writer always use those?
4. **Price.** Does the office type a price on a dealer estimate or order today? If yes, is it the portal's order total?
5. **Job number.** When the office marks an estimate sold, does Access give the next job number by itself, or does someone type it? The writer must take it the same way so two jobs never share a number.
6. **Anything else when sold.** The probe found eight tables. Does the office do anything else by hand on a new dealer order (a note, a team member, a production date)?
7. **Panels.** Singles get one panel row. Probe 2 shows what doubles, bifolds and bypass get.
8. **Door review.** After an upload someone ticks Reviewed on every door. Should written doors arrive unreviewed so that check still happens?
9. **Blank lines.** Answered by the probe: dropped.
10. **Grinyer orders.** Answered 11 Dec: the customer and job are already in Access, so only the doors are written into the existing job.
11. **Split orders.** Part 2 of a split order needs its own Access job today. Should the button make it as a new customer named "SFD Cortes Part 2", or attach it to the first job?
12. **The Access front end.** It is not next to the database on the server (Probe 2 looks further). Where is the file the office opens? Microsoft Access is installed on the server, so a copy of it could be read there for the exact upload code.
13. **Lettered doors.** A door numbered 12A (a split inside an opening) cannot go in DoorOpeningNumber, which the probe shows takes whole numbers only, and today the Excel quietly sends the line position instead, which breaks the rule that door numbers never change. How does the office enter a 12A in Access today?
14. **Quick or hourly.** Should the task check the queue every 2 minutes (written almost at once), or is hourly with the dealer sync enough?
15. **Hinges and handles.** See above.

## What Is Written Where In The Code (For Later)

- Portal: new admin button and preview on the order view, reusing fillUploadDb so the numbers come from one place.
- Supabase: sql/access-write.sql (queue table, admin only helper, log of written IDs), safe to run twice. Edge function pairs with the server task using the existing GIDC_KPI_KEY, so no new secret.
- Server: gidc-access-write.ps1 with Preview and Write modes, one zip with a .bat, numbered steps, scheduled task like the dealer sync.
