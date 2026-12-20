// Supabase Edge Function: qbocallback   (Tools 3.52, 20 Dec 2026)
//
// Andrew, 20 Dec 2026: invoices go straight into QuickBooks Online. This is
// the connection to QuickBooks: the one time Connect QuickBooks sign in, the
// tokens that keep it connected, and a read only scan of the company so the
// invoice builder matches how customers, projects, products and tax codes are
// set up today. Writing is invoicing only (see writing into QuickBooks below).
//
// Two kinds of caller:
//
//  1. Intuit sends the browser back here after the sign in:
//     GET ?code=...&state=...&realmId=...   (this URL is the app's Redirect URI)
//     The code is swapped for tokens, kept in qbo_connection, and the browser
//     goes back to the Tools QuickBooks page.
//
//  2. The Tools QuickBooks page (a signed in administrator, its own token):
//     { "action": "status" }   keys present?, which environment, connected?
//     { "action": "start", "return_to": "https://tools.gidc.ca/quickbooks/" }
//                              answers { url } to send the browser to Intuit
//     { "action": "scan" }     reads the company and keeps the result in qbo_scan
//     { "action": "dealer_check", "invoices": [ <dealer_invoices rows, unsaved> ] }
//                              names every problem, makes nothing
//     { "action": "dealer_send", "ids": [ <dealer_invoices ids> ] }
//                              creates them in QuickBooks, writes qbo_* back
//     { "action": "test_dealer" }   TEST COMPANY ONLY: copies the newest dealer
//                              invoice into the test company (making the dealer
//                              and items there if missing) and keeps the
//                              printed PDF in qbo_test_runs, for a sample
//
// Secrets: QBO_CLIENT_ID, QBO_CLIENT_SECRET, QBO_ENV (sandbox or production).
// Needs sql/qbo-connect.sql. Deploy named exactly qbocallback with Verify JWT
// OFF (Intuit's redirect carries no Supabase token); the page calls are
// checked here with is_admin().

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const SB_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SB_ANON = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SB_SERVICE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const CLIENT_ID = Deno.env.get("QBO_CLIENT_ID") ?? "";
const CLIENT_SECRET = Deno.env.get("QBO_CLIENT_SECRET") ?? "";
const ENV = (Deno.env.get("QBO_ENV") ?? "sandbox").trim().toLowerCase() === "production" ? "production" : "sandbox";

const REDIRECT = `${SB_URL}/functions/v1/qbocallback`;
const AUTH_URL = "https://appcenter.intuit.com/connect/oauth2";
const TOKEN_URL = "https://oauth.platform.intuit.com/oauth2/v1/tokens/bearer";
const API = ENV === "production" ? "https://quickbooks.api.intuit.com" : "https://sandbox-quickbooks.api.intuit.com";
const MINOR = "75";
const DEFAULT_RETURN = "https://tools.gidc.ca/quickbooks/";
const RETURN_OK = /^https:\/\/([a-z0-9]+\.)*gidc\.ca\//;

async function call(what: string, url: string, init: RequestInit, ms = 25000) {
  const stop = new AbortController();
  const t = setTimeout(() => stop.abort(), ms);
  try {
    const r = await fetch(url, { ...init, signal: stop.signal });
    console.log(`${what}: ${r.status}`);
    return r;
  } finally { clearTimeout(t); }
}

// ---- database, as the service role ----------------------------------------
const svc = { apikey: SB_SERVICE, Authorization: `Bearer ${SB_SERVICE}`, "Content-Type": "application/json" };
async function dbGet(path: string) {
  const r = await call("db get", `${SB_URL}/rest/v1/${path}`, { headers: svc });
  if (!r.ok) throw new Error(`Database read refused (${r.status}). Is sql/qbo-connect.sql installed?`);
  return await r.json();
}
async function dbWrite(method: string, path: string, body: unknown, prefer = "return=minimal") {
  const r = await call(`db ${method}`, `${SB_URL}/rest/v1/${path}`,
    { method, headers: { ...svc, Prefer: prefer }, body: JSON.stringify(body) });
  if (!r.ok) throw new Error(`Database write refused (${r.status}): ${(await r.text()).slice(0, 200)}`);
  return prefer.includes("representation") ? await r.json() : null;
}

// ---- who is calling ---------------------------------------------------------
async function adminId(req: Request): Promise<string | null> {
  const auth = req.headers.get("authorization") ?? "";
  if (SB_SERVICE && auth === `Bearer ${SB_SERVICE}`) return "00000000-0000-0000-0000-000000000000";
  // a service key in either form (the install Action's samples): only a
  // service key may read qbo_connection at all
  const tok = auth.replace(/^Bearer\s+/, "");
  if (tok.startsWith("sb_secret_") || tok.split(".").length === 3) {
    const t = await call("service check", `${SB_URL}/rest/v1/qbo_connection?select=env&limit=1`, { headers: { apikey: tok, Authorization: `Bearer ${tok}` } });
    if (t.ok && !tok.startsWith("sb_publishable_")) {
      const u = await call("auth user", `${SB_URL}/auth/v1/user`, { headers: { apikey: SB_ANON, Authorization: auth } });
      if (!u.ok) return "00000000-0000-0000-0000-000000000000";
    }
  }
  if (!/^Bearer\s+\S+/.test(auth)) return null;
  const u = await call("auth user", `${SB_URL}/auth/v1/user`, { headers: { apikey: SB_ANON, Authorization: auth } });
  if (!u.ok) return null;
  const user = await u.json();
  const a = await call("is_admin", `${SB_URL}/rest/v1/rpc/is_admin`,
    { method: "POST", headers: { apikey: SB_ANON, Authorization: auth, "Content-Type": "application/json" }, body: "{}" });
  if (!a.ok) return null;
  return (await a.json()) === true ? String(user.id) : null;
}

// ---- Intuit tokens ----------------------------------------------------------
const basic = () => "Basic " + btoa(`${CLIENT_ID}:${CLIENT_SECRET}`);
async function tokenCall(form: Record<string, string>) {
  const r = await call("intuit token", TOKEN_URL, {
    method: "POST",
    headers: { Authorization: basic(), Accept: "application/json", "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams(form).toString(),
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok || !j.access_token) throw new Error(`QuickBooks refused the sign in (${r.status} ${j.error ?? ""})`);
  return j as { access_token: string; refresh_token: string; expires_in: number; x_refresh_token_expires_in?: number };
}
const later = (s?: number) => s ? new Date(Date.now() + (s - 60) * 1000).toISOString() : null;

async function connection() {
  const rows = await dbGet(`qbo_connection?env=eq.${ENV}&select=*`);
  return rows[0] ?? null;
}
// A good access token, refreshed when it has under five minutes left.
async function accessToken() {
  const c = await connection();
  if (!c) throw new Error("QuickBooks is not connected yet. Press Connect QuickBooks first.");
  if (new Date(c.access_expires).getTime() - Date.now() > 5 * 60 * 1000) return c;
  const t = await tokenCall({ grant_type: "refresh_token", refresh_token: c.refresh_token });
  const upd = {
    access_token: t.access_token, refresh_token: t.refresh_token || c.refresh_token,
    access_expires: later(t.expires_in), refresh_expires: later(t.x_refresh_token_expires_in) ?? c.refresh_expires,
    refreshed_at: new Date().toISOString(),
  };
  await dbWrite("PATCH", `qbo_connection?env=eq.${ENV}`, upd);
  return { ...c, ...upd };
}

// ---- QuickBooks reads -------------------------------------------------------
async function qbo(c: { realm_id: string; access_token: string }, path: string) {
  const sep = path.includes("?") ? "&" : "?";
  const r = await call(`qbo ${path.slice(0, 40)}`, `${API}/v3/company/${c.realm_id}/${path}${sep}minorversion=${MINOR}`,
    { headers: { Authorization: `Bearer ${c.access_token}`, Accept: "application/json" } });
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(`QuickBooks read refused (${r.status}): ${JSON.stringify(j).slice(0, 300)}`);
  return j;
}
async function queryAll(c: { realm_id: string; access_token: string }, entity: string, where = "") {
  const out: any[] = [];
  for (let start = 1; start < 20000; start += 1000) {
    const q = `select * from ${entity}${where ? " where " + where : ""} startposition ${start} maxresults 1000`;
    const j = await qbo(c, `query?query=${encodeURIComponent(q)}`);
    const rows = j.QueryResponse?.[entity] ?? [];
    out.push(...rows);
    if (rows.length < 1000) break;
  }
  return out;
}
const ref = (r: any) => r ? { id: r.value, name: r.name } : null;

async function scan(userId: string) {
  const c = await accessToken();
  const info = (await qbo(c, `companyinfo/${c.realm_id}`)).CompanyInfo ?? {};
  const prefs = (await qbo(c, "preferences")).Preferences ?? {};
  const customers = await queryAll(c, "Customer");
  const items = await queryAll(c, "Item");
  const taxCodes = await queryAll(c, "TaxCode");
  const taxRates = await queryAll(c, "TaxRate");
  const terms = await queryAll(c, "Term");
  let classes: any[] = [], departments: any[] = [];
  try { classes = await queryAll(c, "Class"); } catch (_) { /* classes off */ }
  try { departments = await queryAll(c, "Department"); } catch (_) { /* locations off */ }
  const invoices = (await qbo(c, `query?query=${encodeURIComponent("select * from Invoice orderby MetaData.CreateTime desc maxresults 25")}`))
    .QueryResponse?.Invoice ?? [];

  const top = customers.filter((x) => !x.ParentRef);
  const projects = customers.filter((x) => x.IsProject);
  const subs = customers.filter((x) => x.ParentRef && !x.IsProject);
  const result = {
    company: {
      name: info.CompanyName, legal: info.LegalName, country: info.Country,
      address: info.CompanyAddr, email: info.Email?.Address, phone: info.PrimaryPhone?.FreeFormNumber,
    },
    preferences: {
      multicurrency: prefs.CurrencyPrefs?.MultiCurrencyEnabled?.value ?? prefs.CurrencyPrefs?.MultiCurrencyEnabled,
      home_currency: prefs.CurrencyPrefs?.HomeCurrency?.value,
      custom_txn_numbers: prefs.SalesFormsPrefs?.CustomTxnNumbers,
      deposit_on_invoice: prefs.SalesFormsPrefs?.AllowDeposit,
      discount_on_invoice: prefs.SalesFormsPrefs?.AllowDiscount,
      shipping_on_invoice: prefs.SalesFormsPrefs?.AllowShipping,
      service_date: prefs.SalesFormsPrefs?.AllowServiceDate,
      default_terms: ref(prefs.SalesFormsPrefs?.DefaultTerms),
      default_message: prefs.SalesFormsPrefs?.DefaultCustomerMessage,
      custom_fields: prefs.SalesFormsPrefs?.CustomField,
      projects_on: prefs.OtherPrefs?.NameValue?.find?.((n: any) => /project/i.test(n.Name)) ?? null,
      tax: prefs.TaxPrefs,
      classes_on: prefs.AccountingInfoPrefs?.ClassTrackingPerTxnLine || prefs.AccountingInfoPrefs?.ClassTrackingPerTxn,
      locations_on: prefs.AccountingInfoPrefs?.TrackDepartments,
    },
    counts: { customers: top.length, projects: projects.length, sub_customers: subs.length, items: items.length },
    customers: top.map((x) => ({
      id: x.Id, name: x.DisplayName, company: x.CompanyName, currency: x.CurrencyRef?.value, active: x.Active,
      email: x.PrimaryEmailAddr?.Address, phone: x.PrimaryPhone?.FreeFormNumber, terms: ref(x.SalesTermRef),
      tax_code: ref(x.DefaultTaxCodeRef), taxable: x.Taxable, balance: x.Balance,
    })),
    projects: projects.map((x) => ({ id: x.Id, name: x.DisplayName, parent: ref(x.ParentRef), currency: x.CurrencyRef?.value, active: x.Active })),
    sub_customers: subs.map((x) => ({ id: x.Id, name: x.DisplayName, parent: ref(x.ParentRef), currency: x.CurrencyRef?.value, active: x.Active })),
    items: items.map((x) => ({
      id: x.Id, name: x.Name, full: x.FullyQualifiedName, type: x.Type, active: x.Active, price: x.UnitPrice,
      description: x.Description, income: ref(x.IncomeAccountRef), tax_code: ref(x.SalesTaxCodeRef), taxable: x.Taxable,
    })),
    tax_codes: taxCodes.map((x) => ({ id: x.Id, name: x.Name, description: x.Description, active: x.Active,
      rates: (x.SalesTaxRateList?.TaxRateDetail ?? []).map((d: any) => ref(d.TaxRateRef)) })),
    tax_rates: taxRates.map((x) => ({ id: x.Id, name: x.Name, rate: x.RateValue, agency: ref(x.AgencyRef), active: x.Active })),
    terms: terms.map((x) => ({ id: x.Id, name: x.Name, days: x.DueDays, active: x.Active })),
    classes: classes.map((x) => ({ id: x.Id, name: x.FullyQualifiedName })),
    locations: departments.map((x) => ({ id: x.Id, name: x.FullyQualifiedName })),
    recent_invoices: invoices.map((x: any) => ({
      id: x.Id, number: x.DocNumber, date: x.TxnDate, due: x.DueDate, customer: ref(x.CustomerRef), project: ref(x.ProjectRef),
      currency: x.CurrencyRef?.value, rate: x.ExchangeRate, total: x.TotalAmt, balance: x.Balance, deposit: x.Deposit,
      terms: ref(x.SalesTermRef), message: x.CustomerMemo?.value, memo: x.PrivateNote, custom: x.CustomField,
      tax: x.TxnTaxDetail ? { total: x.TxnTaxDetail.TotalTax, code: ref(x.TxnTaxDetail.TxnTaxCodeRef) } : null,
      global_tax: x.GlobalTaxCalculation, template: ref(x.CustomFormStyleRef ?? null),
      lines: (x.Line ?? []).map((l: any) => ({
        type: l.DetailType, amount: l.Amount, description: l.Description,
        item: ref(l.SalesItemLineDetail?.ItemRef), qty: l.SalesItemLineDetail?.Qty, price: l.SalesItemLineDetail?.UnitPrice,
        tax_code: ref(l.SalesItemLineDetail?.TaxCodeRef), service_date: l.SalesItemLineDetail?.ServiceDate,
        discount: l.DiscountLineDetail ? { percent: l.DiscountLineDetail.DiscountPercent, based: l.DiscountLineDetail.PercentBased } : undefined,
      })),
    })),
  };
  await dbWrite("POST", "qbo_scan", { env: ENV, realm_id: c.realm_id, scanned_by: userId, result });
  return result;
}

// ---- writing into QuickBooks ------------------------------------------------
// Andrew 20 Dec 2026: invoicing only. This file creates Customers (test company
// only, for samples), Items (test company only), and Invoices, and reads the
// rest. It never makes a Payment or any other money record.
type Conn = { realm_id: string; access_token: string };
async function qboPost(c: Conn, entity: string, body: unknown) {
  const r = await call(`qbo post ${entity}`, `${API}/v3/company/${c.realm_id}/${entity}?minorversion=${MINOR}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${c.access_token}`, Accept: "application/json", "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok) {
    const e = j?.Fault?.Error?.[0];
    throw new Error(`QuickBooks refused the ${entity} (${r.status}): ${e ? `${e.Message} ${e.Detail ?? ""}` : JSON.stringify(j).slice(0, 300)}`);
  }
  return j;
}
async function qboPdf(c: Conn, invoiceId: string) {
  const r = await call("qbo pdf", `${API}/v3/company/${c.realm_id}/invoice/${invoiceId}/pdf?minorversion=${MINOR}`,
    { headers: { Authorization: `Bearer ${c.access_token}`, Accept: "application/pdf" } }, 40000);
  if (!r.ok) throw new Error(`QuickBooks would not print the invoice (${r.status})`);
  const u = new Uint8Array(await r.arrayBuffer());
  let s = ""; for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode(...u.subarray(i, i + 0x8000));
  return btoa(s);
}
const q1 = async (c: Conn, sql: string) =>
  ((await qbo(c, `query?query=${encodeURIComponent(sql)}`)).QueryResponse ?? {}) as Record<string, any[]>;
const esc = (s: string) => String(s).replace(/\\/g, "\\\\").replace(/'/g, "\\'");
const norm = (s: unknown) => String(s ?? "").trim().toLowerCase().replace(/\s+/g, " ");
const money2 = (n: unknown) => Math.round((Number(n) || 0) * 100) / 100;

// The letters on the printed invoice are QuickBooks Canada's tax code
// abbreviations. The dealer settings keep the letter (E, Z, H).
const TAX_BY_LETTER: Record<string, string[]> = {
  E: ["exempt"], Z: ["zero-rated", "zero rated"], H: ["hst on"], G: ["gst"], O: ["out of scope"],
};
async function lookups(c: Conn) {
  const [items, taxCodes, terms] = await Promise.all([queryAll(c, "Item"), queryAll(c, "TaxCode"), queryAll(c, "Term")]);
  return { items, taxCodes, terms };
}
function findItem(L: Awaited<ReturnType<typeof lookups>>, name: string) {
  const n = norm(name);
  return L.items.find((x) => x.Active !== false && norm(x.FullyQualifiedName) === n) ??
    L.items.find((x) => x.Active !== false && norm(x.Name) === n) ?? null;
}
function findTax(L: Awaited<ReturnType<typeof lookups>>, code: string) {
  const c = String(code ?? "").trim();
  const names = TAX_BY_LETTER[c.toUpperCase()] ?? [norm(c)];
  return L.taxCodes.find((x) => names.includes(norm(x.Name))) ?? L.taxCodes.find((x) => norm(x.Name) === norm(c)) ?? null;
}
async function findCustomer(c: Conn, name: string) {
  const r = await q1(c, `select * from Customer where DisplayName = '${esc(name)}'`);
  return (r.Customer ?? []).find((x: any) => !x.ParentRef) ?? (r.Customer ?? [])[0] ?? null;
}
// The office makes the project by hand (Andrew 20 Dec). Found by its name
// under the customer; until then the invoice goes on the customer and is
// moved onto the project once it appears.
async function findProject(c: Conn, parentId: string, projectName: string) {
  if (!projectName) return null;
  const r = await q1(c, `select * from Customer where Job = true`);
  const want = norm(projectName);
  return (r.Customer ?? []).find((x: any) => x.ParentRef?.value === parentId && norm(x.DisplayName) === want) ?? null;
}

// One dealer_invoices row into a QuickBooks invoice body. Throws a plain
// sentence naming everything missing, so the preview can say it.
async function dealerInvoiceBody(c: Conn, rec: any, L: Awaited<ReturnType<typeof lookups>>, opts: { makeMissing?: boolean; address?: any } = {}) {
  const problems: string[] = [];
  let cust = await findCustomer(c, rec.customer);
  if (!cust && opts.makeMissing && rec.currency && rec.currency !== "CAD") {
    try { await qboPost(c, "companycurrency", { Code: rec.currency }); } catch (_) { /* already on */ }
  }
  if (!cust && opts.makeMissing) cust = (await qboPost(c, "customer", {
    DisplayName: rec.customer, CompanyName: rec.customer, CurrencyRef: { value: rec.currency || "USD" },
  })).Customer;
  if (!cust) problems.push(`The dealer "${rec.customer}" is not a customer in QuickBooks. Type it exactly as QuickBooks has it.`);
  else if (rec.currency && cust.CurrencyRef?.value && cust.CurrencyRef.value !== rec.currency)
    problems.push(`"${rec.customer}" is a ${cust.CurrencyRef.value} customer in QuickBooks, but this invoice is in ${rec.currency}.`);
  const po = String(rec.lines?.[0]?.po ?? "").trim();
  let project = cust ? await findProject(c, cust.Id, po) : null;
  // Test company only: stands in for the project the office would make, so
  // the sample shows "Dealer:Job" at the top like a real invoice.
  if (cust && opts.makeMissing && opts.address && ENV === "sandbox") {
    cust = (await qboPost(c, "customer", { Id: cust.Id, SyncToken: cust.SyncToken, sparse: true,
      CompanyName: rec.customer, BillAddr: opts.address, ShipAddr: opts.address })).Customer;
  }
  const titled = po.toLowerCase().replace(/(^|\s)\S/g, (m) => m.toUpperCase());
  if (cust && !project && po && opts.makeMissing) project = (await qboPost(c, "customer", {
    DisplayName: titled.slice(0, 100), Job: true, BillWithParent: true, ParentRef: { value: cust.Id },
    CurrencyRef: { value: cust.CurrencyRef?.value ?? rec.currency ?? "USD" },
  })).Customer;
  // Test company only: an earlier sample made the job as "JUNker 5661";
  // put the name right so the sample reads like the real books.
  if (project && opts.makeMissing && ENV === "sandbox" && po && project.DisplayName !== titled.slice(0, 100))
    project = (await qboPost(c, "customer", { Id: project.Id, SyncToken: project.SyncToken, sparse: true,
      DisplayName: titled.slice(0, 100) })).Customer;
  const lines: any[] = [];
  for (const l of rec.lines ?? []) {
    let item = findItem(L, l.item);
    if (!item && opts.makeMissing) {
      const acct = (await q1(c, "select * from Account where AccountType = 'Income' maxresults 1")).Account?.[0];
      item = (await qboPost(c, "item", { Name: String(l.item).slice(0, 100), Type: "Service", IncomeAccountRef: { value: acct.Id } })).Item;
      L.items.push(item);
    }
    if (!item) { problems.push(`The item "${l.item}" is not in QuickBooks.`); continue; }
    const tax = findTax(L, l.tax);
    if (!tax) problems.push(`The tax code "${l.tax}" is not in QuickBooks.`);
    // Andrew 20 Dec: the discount goes in as a real negative line
    const isDiscount = /discount/i.test(String(l.item)) || /^\s*discount\b/i.test(String(l.desc));
    const sign = isDiscount ? -1 : 1;
    const rate = sign * Math.abs(money2(l.rate));
    const qty = Number(l.qty) || 0;
    lines.push({
      DetailType: "SalesItemLineDetail", Amount: money2(rate * qty), Description: String(l.desc ?? "").slice(0, 4000),
      SalesItemLineDetail: { ItemRef: { value: item.Id }, Qty: qty, UnitPrice: rate, ...(tax ? { TaxCodeRef: { value: tax.Id } } : {}) },
    });
  }
  const term = L.terms.find((t) => norm(t.Name) === norm(rec.lines?.[0]?.terms)) ?? null;
  if (problems.length) throw new Error(problems.join(" "));
  // Bill to and Ship to are the DEALER's (Andrew 20 Dec: "Dealer:Job" on top,
  // the dealer's name and address below). Copied onto this invoice only; the
  // dealer's customer record in QuickBooks is never changed.
  const named = (a: any) => {
    if (!a) return undefined;
    const nm = cust.CompanyName || cust.DisplayName;
    const x = { ...a }; delete x.Id;
    if (norm(x.Line1) === norm(nm)) return x;
    return { Line1: nm, Line2: x.Line1, Line3: x.Line2, City: x.City, CountrySubDivisionCode: x.CountrySubDivisionCode,
      PostalCode: x.PostalCode, Country: x.Country };
  };
  const body: any = {
    DocNumber: String(rec.invoice_no ?? "").slice(0, 21) || undefined,
    TxnDate: rec.invoice_date ?? undefined,
    CustomerRef: { value: (project ?? cust).Id },
    CurrencyRef: { value: cust.CurrencyRef?.value ?? rec.currency ?? "USD" },
    GlobalTaxCalculation: "TaxExcluded",
    PrivateNote: `GIDC dealer portal. PO ${po}${rec.pallet_name ? `, pallet ${rec.pallet_name}` : ""}.`.slice(0, 4000),
    Line: lines,
    ...(term ? { SalesTermRef: { value: term.Id } } : {}),
    ...(cust.BillAddr ? { BillAddr: named(cust.BillAddr) } : {}),
    ...(cust.ShipAddr || cust.BillAddr ? { ShipAddr: named(cust.ShipAddr || cust.BillAddr) } : {}),
  };
  return { body, customer: cust, project, projectName: po };
}

// The pallet's Create In QuickBooks (portal). check: nothing is made, every
// problem is named. send: each recorded dealer_invoices row not yet in
// QuickBooks is created, and what QuickBooks made is written back on the row.
async function dealerCheck(recs: any[]) {
  const c = await accessToken();
  const L = await lookups(c);
  const out = [];
  for (const rec of recs ?? []) {
    try {
      const { customer, project, projectName } = await dealerInvoiceBody(c, rec, L);
      const dup = rec.invoice_no ? (await q1(c, `select Id from Invoice where DocNumber = '${esc(rec.invoice_no)}'`)).Invoice ?? [] : [];
      out.push({ order_id: rec.order_id, ok: !dup.length, customer: customer?.DisplayName,
        project: project?.DisplayName ?? null, expected_project: projectName,
        problem: dup.length ? `Invoice ${rec.invoice_no} is already in QuickBooks.` : null });
    } catch (e) {
      out.push({ order_id: rec.order_id, ok: false, problem: String((e as Error).message ?? e) });
    }
  }
  return { env: ENV, results: out };
}
async function dealerSend(ids: string[]) {
  const c = await accessToken();
  const L = await lookups(c);
  const list = (ids ?? []).map((x) => String(x)).filter((x) => /^[0-9a-f-]{36}$/i.test(x));
  if (!list.length) return { env: ENV, results: [] };
  const rows = await dbGet(`dealer_invoices?id=in.(${list.join(",")})&voided_at=is.null&select=*`);
  const out = [];
  for (const rec of rows) {
    if (rec.qbo_id && rec.qbo_env === ENV) { out.push({ id: rec.id, ok: true, qbo_doc: rec.qbo_doc, already: true }); continue; }
    try {
      const { body, project, projectName } = await dealerInvoiceBody(c, rec, L);
      const inv = (await qboPost(c, "invoice", body)).Invoice;
      const upd = { qbo_id: inv.Id, qbo_env: ENV, qbo_doc: inv.DocNumber, qbo_customer_ref: inv.CustomerRef?.value,
        qbo_project: project ? null : projectName, qbo_sent_at: new Date().toISOString(), qbo_error: null };
      await dbWrite("PATCH", `dealer_invoices?id=eq.${rec.id}`, upd);
      out.push({ id: rec.id, ok: true, qbo_doc: inv.DocNumber, total: inv.TotalAmt, on_project: Boolean(project) });
    } catch (e) {
      const m = String((e as Error).message ?? e);
      await dbWrite("PATCH", `dealer_invoices?id=eq.${rec.id}`, { qbo_error: m.slice(0, 1000) });
      out.push({ id: rec.id, ok: false, problem: m });
    }
  }
  return { env: ENV, results: out };
}

async function testDealer(userId: string, invoiceId?: string) {
  if (ENV !== "sandbox") throw new Error("Samples are only made in the test company.");
  const c = await accessToken();
  const rows = await dbGet(invoiceId
    ? `dealer_invoices?id=eq.${encodeURIComponent(invoiceId)}&select=*`
    : "dealer_invoices?voided_at=is.null&charge=eq.charge&select=*&order=created_at.desc&limit=1");
  const rec = rows[0];
  if (!rec) throw new Error("No dealer invoice to copy yet.");
  const run: Record<string, unknown> = { env: ENV, kind: "dealer", ran_by: userId,
    source: { id: rec.id, invoice_no: rec.invoice_no, customer: rec.customer, currency: rec.currency, lines: rec.lines } };
  try {
    const L = await lookups(c);
    // a sample number, so it never takes one the real books will want;
    // pressed again, the next sample is T1257.2, T1257.3 and so on
    const base = `T${rec.invoice_no}`;
    const prior = (await q1(c, `select Id from Invoice where DocNumber like '${esc(base)}%'`)).Invoice ?? [];
    const sampleNo = prior.length ? `${base}.${prior.length + 1}` : base;
    const st = rec.dealer_id ? (await dbGet(`invoice_settings?dealer_id=eq.${rec.dealer_id}&select=ship_to`))[0] : null;
    const parts = String(st?.ship_to ?? "").split(/\r?\n/).map((x) => x.trim()).filter(Boolean);
    const at = parts.findIndex((x, i) => i > 0 && /^(.*?),?\s+([A-Z]{2})\s+(\d{5}(-\d{4})?|[A-Z]\d[A-Z] ?\d[A-Z]\d)$/.test(x));
    const m = at > 0 ? parts[at].match(/^(.*?),?\s+([A-Z]{2})\s+(\S+(?: \S+)?)$/) : null;
    const address = m ? { Line1: parts.slice(1, at).join(", "), City: m[1], CountrySubDivisionCode: m[2], PostalCode: m[3] } : undefined;
    const { body, project, projectName } = await dealerInvoiceBody(c, { ...rec, invoice_no: sampleNo }, L, { makeMissing: true, address });
    run.sent = body;
    const inv = (await qboPost(c, "invoice", body)).Invoice;
    run.result = { id: inv.Id, doc: inv.DocNumber, total: inv.TotalAmt, currency: inv.CurrencyRef?.value,
      customer: inv.CustomerRef?.name, project: project?.DisplayName ?? null, expected_project: projectName };
    // The name QuickBooks prints at the top of the invoice ("Dealer:Job")
    try {
      const onInv = (await q1(c, `select * from Customer where Id = '${inv.CustomerRef?.value}'`)).Customer?.[0];
      run.result = { ...(run.result as Record<string, unknown>), heading: onInv?.FullyQualifiedName ?? null, customer_is_job: !!onInv?.Job };
    } catch (_) { /* heading is a nice to have */ }
    run.pdf_b64 = await qboPdf(c, inv.Id);
  } catch (e) {
    run.error = String((e as Error).message ?? e);
  }
  await dbWrite("POST", "qbo_test_runs", run);
  return { ...run, pdf_b64: run.pdf_b64 ? "(kept)" : null };
}

// ---- the page that answers the browser after the sign in --------------------
function back(to: string, status: string, why = "") {
  const u = new URL(RETURN_OK.test(to) ? to : DEFAULT_RETURN);
  u.searchParams.set("qbo", status);
  if (why) u.searchParams.set("why", why.slice(0, 200));
  return new Response(null, { status: 302, headers: { Location: u.toString() } });
}

async function callback(url: URL) {
  const state = url.searchParams.get("state") ?? "";
  const code = url.searchParams.get("code") ?? "";
  const realm = url.searchParams.get("realmId") ?? "";
  const rows = state ? await dbGet(`qbo_oauth_state?state=eq.${encodeURIComponent(state)}&select=*`) : [];
  const s = rows[0];
  if (s) await dbWrite("DELETE", `qbo_oauth_state?state=eq.${encodeURIComponent(state)}`, undefined);
  const to = s?.return_to ?? DEFAULT_RETURN;
  if (!s || Date.now() - new Date(s.created_at).getTime() > 20 * 60 * 1000) return back(to, "failed", "The sign in took too long or did not start here. Press Connect QuickBooks again.");
  if (url.searchParams.get("error")) return back(to, "failed", url.searchParams.get("error") ?? "");
  if (!code || !realm) return back(to, "failed", "QuickBooks did not send the company back.");
  if (s.env !== ENV) return back(to, "failed", "The environment changed during the sign in.");
  try {
    const t = await tokenCall({ grant_type: "authorization_code", code, redirect_uri: REDIRECT });
    const row = {
      env: ENV, realm_id: realm, access_token: t.access_token, refresh_token: t.refresh_token,
      access_expires: later(t.expires_in), refresh_expires: later(t.x_refresh_token_expires_in),
      connected_by: s.user_id, connected_at: new Date().toISOString(), refreshed_at: new Date().toISOString(),
    } as Record<string, unknown>;
    try {
      const info = await qbo({ realm_id: realm, access_token: t.access_token }, `companyinfo/${realm}`);
      row.company_name = info.CompanyInfo?.CompanyName ?? null;
    } catch (_) { row.company_name = null; }
    await dbWrite("POST", "qbo_connection?on_conflict=env", row, "resolution=merge-duplicates,return=minimal");
    return back(to, "connected");
  } catch (e) {
    return back(to, "failed", String((e as Error).message ?? e));
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  const url = new URL(req.url);
  try {
    if (req.method === "GET") {
      if (url.searchParams.has("state") || url.searchParams.has("code")) return await callback(url);
      return json({ ok: true, what: "GIDC QuickBooks connection", env: ENV });
    }
    const userId = await adminId(req);
    if (!userId) return json({ error: "Administrators only." }, 403);
    const body = await req.json().catch(() => ({}));
    const keys = Boolean(CLIENT_ID && CLIENT_SECRET);

    if (body.action === "status") {
      const c = await connection();
      return json({
        env: ENV, keys, redirect: REDIRECT,
        connected: c ? { company: c.company_name, realm_id: c.realm_id, connected_at: c.connected_at,
          refresh_expires: c.refresh_expires } : null,
      });
    }
    if (!keys) return json({ error: "The QuickBooks keys are not in Supabase yet (QBO_CLIENT_ID and QBO_CLIENT_SECRET)." }, 400);

    if (body.action === "start") {
      const state = crypto.randomUUID() + crypto.randomUUID().replace(/-/g, "");
      const to = typeof body.return_to === "string" && RETURN_OK.test(body.return_to) ? body.return_to : DEFAULT_RETURN;
      await dbWrite("POST", "qbo_oauth_state", { state, user_id: userId, env: ENV, return_to: to });
      const u = new URL(AUTH_URL);
      u.searchParams.set("client_id", CLIENT_ID);
      u.searchParams.set("response_type", "code");
      u.searchParams.set("scope", "com.intuit.quickbooks.accounting");
      u.searchParams.set("redirect_uri", REDIRECT);
      u.searchParams.set("state", state);
      return json({ url: u.toString() });
    }
    if (body.action === "scan") return json({ ok: true, scan: await scan(userId) });
    if (body.action === "dealer_check") return json({ ok: true, ...(await dealerCheck(body.invoices)) });
    if (body.action === "dealer_send") return json({ ok: true, ...(await dealerSend(body.ids)) });
    if (body.action === "test_dealer") return json({ ok: true, run: await testDealer(userId, body.invoice_id) });
    return json({ error: "Unknown action." }, 400);
  } catch (e) {
    console.log("error", String((e as Error).message ?? e));
    return json({ error: String((e as Error).message ?? e) }, 500);
  }
});
