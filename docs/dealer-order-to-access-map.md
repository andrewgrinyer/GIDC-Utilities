# Dealer Order Straight Into Access: The Map

Draft 3, 11 Dec 2026, after both read only probes and Andrew's screenshot. Nothing is built. This is what would be written where, for Andrew to check before anything touches Access.

## The Idea In One Paragraph

Today an admin opens the order on the dealer portal, downloads the Excel order form, makes the customer in Access by hand, marks it sold, and uploads the Excel into the order. The new way: an admin presses **Write To Access** on the order in the dealer portal. The portal cannot reach Access itself (Access lives on SVR-GDDC inside the office), so the press puts the order in a queue in Supabase. A new scheduled task on SVR-GDDC, the same kind as the dealer sync, picks it up within a couple of minutes, writes the customer, the order and the doors into Grinyer_be.accdb in one go (all or nothing), and sends the new Order Number back to the portal, so the order is linked straight away.

## Andrew's Answers (11 Dec, evening)

1. Phone and province: the dealer's own phone and state. Yes.
2. Sales associate Andrew (2), created by Ashley (3). Yes.
3. Price: dealer orders go in at $1.00. Grinyer orders already have their price in Access, so it is not touched.
4. Doors arrive already ticked Reviewed.
5. Split orders: Part 2 gets its own new Access job, and the doors moved to Part 2 are deleted from the original Access job. This works for Grinyer orders too. This is the one place the writer removes rows, so the preview lists every row it will delete, and a full copy of each deleted row is kept so it can be put back.
6. Lettered doors: the number stays the door number and the letter is the Position on the panel rows (doubles A and P, bypass, bifold and pivot A B C D), with the Pin and Stop boxes. So 12P on a split part is door 12 with only its P panel row.
7. Speed: straight into Access when submit is pressed, no waiting for an hourly pull. See How It Gets There Instantly.
8. Router, ReRail, ReStile and Bore Handle boxes are ticked automatically by the door rules.

## How It Gets There Instantly

The office server cannot be reached from the internet, and it should stay that way. So a small program runs on SVR-GDDC all the time and keeps a live connection open out to Supabase (the same kind of connection the portal uses to show live updates). The moment the order is submitted, Supabase tells it, and it writes into Access within seconds. Nothing is opened inward on the office network. If the server was off or restarting, it catches up the moment it is back. It runs as a Windows service or a task that starts with the server and restarts itself.

## From The Estimate Details Screenshot (Andrew, 11 Dec)

Client Name "2685 SFD Andruczyk" is First Name, a space, Last Name. Contact first name "2685", last name "SFD Andruczyk". Site Address shows Address1, City, Province. Phone is the dealer's (954). Products: Doors ticked. Sale Type Deal Doors, Sales Associate Andrew Grinyer, Showroom Mississauga, Estimate Status Sold, Price $1.00. This one shows Lead Source Repeat Customer, the last three show Whole Sale Dealer (46); the writer uses Whole Sale Dealer.

**Names (Andrew, 11 Dec):** Last Name = dealer code + the order customer's last name ("SFD Andruczyk"). First Name = the street number of the customer's address ("2685"), so two SFD customers called Smith stay apart. In the screenshot the Site Address (10392 W State Rd 84, Davie, FL) is South Florida Doors' own address, not the customer's, which matches the probe (2 cities per dealer, the dealer's phone). So Address1, City, Province and Phone come from the dealer's record; only the street number comes from the customer.

Confirmed by Andrew: estimate status Sold, order status To Be Ordered, every other field filled the same as completed orders. Submit = a Grinyer admin pressing Write To Access. Double doors keep matching what Access has now (A Active, B).

## Two Kinds Of Order (Andrew, 11 Dec)

- **Outside dealer orders** (SFD, CIN, CDC, PIT): Access has nothing yet, so the button writes all three parts below: the customer, the order and the doors.
- **Grinyer orders** (sold jobs from the Quotation Utility): the customer and the job are already in Access, with no doors. Parts 1 and 2 are skipped. The button writes only the doors (Part 3) into that existing job, found through the Access link the job already carries. If that job already has any door lines, it stops and asks rather than add a second set.

## The Goal: Every Field Filled, Nothing Typed (Andrew, 11 Dec)

Andrew: everything fills in automatically. Hardware, handles, colour and the rest are already in the Proliner file on the portal order, the Quotation Utility job, Final Measure or the dealer portal. Where each door field comes from:

| Access field | Source, first that has it |
|---|---|
| Hinge Quantity, Size, Radius | Proliner XML on the portal order (already read: hQty, hSize, hRadius, also backset and side), then Final Measure (hQty, hSize) |
| Handle Type, Handle, Trim Style, Handle Style, Handle Finish | Quotation Utility job (handleType, handleStyle, hwColour on each line), turned into Access numbers with the same Data sheet table the Excel uses (the v21 table, see handle IDs) |
| Paint Colour ID and Paint Colour Name | portal line paint colour |
| Mag catch, astragal, flush bolt, router, bore, roller sets, panel cut, blank sizes, panels | worked out from door type and size, the same sums the Access front end does |
| Order Slab Width and Height | Quotation Utility slab (slabW, slabH) or Proliner door size, else the front end sum |
| Door Order Reviewed | left unticked unless Andrew says otherwise (Question 8) |

Outside dealer orders have no Quotation Utility job, so handles come only if the dealer's Proliner file or order form has them; otherwise those stay 0 as today.

## The Rule That Keeps It Safe

**The doors must land in Access exactly as the Excel upload puts them there today, value for value.** The upload already says which table and column each value goes to (rows 2 and 36 of the UploadTemplate sheet), and the portal already works out every number for it (fillUploadDb). The writer uses that same code, so there is one source of truth and the UploadTemplate and Pricing Sheet do not change.

---

## What The First Probe Found (11 Dec, last 3 dealer orders: CIN, CIN, CDC)

Making a dealer customer by hand and marking it sold writes **eight tables**, not two: Clients, Contacts, Addresses, Estimates, ProductsSelected (with 12 ProductsSelectedDetails rows), ProductsSelectedList and Orders. The upload then writes DoorOrders and one DoorOrderPanels row per line. The writer has to make every one of these, the same way, or Access screens may show the customer half made. Probe 2 reads the Contacts, Addresses and ProductsSelectedList columns and the 12 detail rows.

Grinyer retail orders in Access have **no door lines at all** (all 3 checked had 0), which matches what you said.

## What Probe 2 Found (11 Dec)

**The customer.** Clients gets ClientName. Contacts gets first name, last name and phone, Primary yes, Active yes. Addresses gets Address1, City and Province, Billing yes, Active yes. ProductsSelectedList gets "Doors". The 12 detail rows are Templated, Ordered and Hardware Ordered set to 2, and Cost of Doors, Hardware, Shipping, Door ETA, Arrival, Cut, Prime, Paint and Packaging dates set to 0, all made by Ashley.

**The codes.** Estimate status 7 = Sold. Order status 4 = To Be Ordered. Sale type 4 = Deal Doors. Lead source 46 = Whole Sale Dealer. Location 2 = Mississauga. Sales associate 2 = Andrew. Created by 3 = Ashley. Door lines made by the upload say created by 1 (Nadene).

**Numbers.** EstimateNo and OrderNo both go up by one each time (EstimateNo 10903, OrderNo 5291 today). Each has one number already used twice, so the writer takes the highest plus one inside its transaction and checks it is free.

**What the office types for a dealer customer (last 20 per dealer).** First Name is the street number from the address on almost every order (Question 1 answered). The phone is nearly always the same number per dealer, so it is the dealer's phone (Question 2 answered: use the dealer's phone from the portal). Province is the dealer's state (FL, OH, IL, PA). No postal code.

**The doors: the upload works these out itself.**

| Door type | Slab (Order) width | Panel rows | Other sums it does |
|---|---|---|---|
| Single swing (1) | opening | 1 row, A | |
| Double swing (2), Dummy (7), AST (8) | opening divided by 2 | A Active, B | Blank (resized) = slab |
| Bifold (3) | rounded slab per door | 2 per door: A B on door 1, C D on door 2, pins on A and D | Panel cut width: one door 15.75 on 32 (half less 0.25), two doors 14.53 on 58.875 (quarter less 0.1875). Panel cut height = opening height less 1.5 |
| Bypass (4) | (opening + 1 overlap) divided by 2 | A, B | Overlap 1, panel cut = slab, panel cut height = opening height less 2.5, roller sets 2 |
| Barn (5) | opening divided by doors | A, B | panel cut = slab, panel cut height = opening height |
| Pocket (6) | rounded slab | A, B on doubles | panel cut width = opening divided by doors |
| Types 9 and 10 | rounded slab | A (B on 10, A Active) | Blank width = opening less 0.625 (type 9) or (opening less 0.75) divided by 2 (type 10); Blank height = opening height less 2.5 |

PreviousDoorCount on panel rows is the number of doors on the lines before it.

**Which rules win (Andrew, 11 Dec): the dealer portal's own sizing rules** (panelPlan, panelCut, stock blank lists, bypass overlap, Proliner cut sizes). One set of rules everywhere. The Access front end is only a cross check: before the first write, the portal's rules are run over recent orders already in Access and every difference is shown to Andrew.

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
2. The portal shows the whole map for that one order first (including any rows a split will delete): the customer, the order and every door line with every value that will be written. Nothing goes until the admin presses **Yes, Write It**.
3. The order goes into a queue in Supabase.
4. The program on SVR-GDDC hears about it within seconds, checks it again, and writes everything inside one transaction: if any single row fails, nothing at all is written.
5. It sends back the new EstimateID, OrderID and OrderNo. The portal links the order and shows "Written to Access, Job 5123".
6. Every row it wrote is logged by its ID, so one order can be taken back out cleanly.

## The Guards

- **Never twice.** An order already linked to Access, or already written, cannot be written again. A customer in Access with the same dealer tag, last name and address stops the write and asks.
- **A door with no number, or a style, colour or door type that turns into 0, stops the write.** Today the Excel quietly sends a 0 (the 4 Panel Ture Shaker case); here it refuses and names the line.
- **Admins only**, through a helper, as everything else.
- **No change to the Excel.** The Download The Order Form button stays exactly as it is, as the fallback.
- **The writer only adds new rows**, except the split case in answer 5, where it deletes exactly the moved doors from the original job and keeps a copy of each.

## How We Prove It Before The First Real One

1. **Probe (read only).** Shows exactly which columns the office and the upload fill on the last three dealer orders, and every column's rules. Zip attached.
2. **Practice on a copy.** Take an order that was already done the old way. The writer writes it into a COPY of Grinyer_be.accdb. We compare every column of every row with what the old way produced. Zero differences before going further.
3. **Preview on the live database.** The task prints exactly what it would write and writes nothing.
4. **The first real one, together.** A backup copy of Grinyer_be.accdb is taken first, then one order is written while you watch, and you open it in Access and check it.

---

## Questions For Andrew

1. **First name.** Answered by Probe 2: the street number.
2. **Phone and province.** Probe 2 shows the office uses the dealer's own phone and the dealer's state. The writer takes both from the dealer's record in the portal. Confirm.
3. **Who it is made by.** Sales associate Andrew, created by Ashley, as today? Door lines as Nadene (1), as the upload does?
4. **Price.** Does the office type a price on a dealer estimate or order today? If yes, is it the portal's order total?
5. **Job number.** Answered by Probe 2: highest plus one.
6. **Anything else when sold.** The probe found eight tables. Does the office do anything else by hand on a new dealer order (a note, a team member, a production date)?
7. **Panels.** Answered by Probe 2 (table above).
8. **Door review.** After an upload someone ticks Reviewed on every door. Should written doors arrive unreviewed so that check still happens?
9. **Blank lines.** Answered by the probe: dropped.
10. **Grinyer orders.** Answered 11 Dec: the customer and job are already in Access, so only the doors are written into the existing job.
11. **Split orders.** Part 2 of a split order needs its own Access job today. Should the button make it as a new customer named "SFD Cortes Part 2", or attach it to the first job?
12. **The Access front end.** Found: Front End - Versions, newest v2.9.5 (24 Nov 2026). Is that the one the office uses? Step 3 reads a copy of it.
13. **Lettered doors.** A door numbered 12A (a split inside an opening) cannot go in DoorOpeningNumber, which the probe shows takes whole numbers only, and today the Excel quietly sends the line position instead, which breaks the rule that door numbers never change. How does the office enter a 12A in Access today?
14. **Quick or hourly.** Should the task check the queue every 2 minutes (written almost at once), or is hourly with the dealer sync enough?
15. **Hinges and handles.** Answered 11 Dec: fill everything automatically (see The Goal).

## What Is Written Where In The Code (For Later)

- Portal: new admin button and preview on the order view, reusing fillUploadDb so the numbers come from one place.
- Supabase: sql/access-write.sql (queue table, admin only helper, log of written IDs), safe to run twice. Edge function pairs with the server task using the existing GIDC_KPI_KEY, so no new secret.
- Server: gidc-access-write.ps1 with Preview and Write modes, one zip with a .bat, numbered steps, scheduled task like the dealer sync.
