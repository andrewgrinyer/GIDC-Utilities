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
//     { "action": "test_retail", "job_id": "..." }   TEST COMPANY ONLY: the signed
//                              contract's invoice (job.data.qboInvoice, from the
//                              Quotation Utility) as a sample T<Access job no>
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

let lastTid = "";
const tidNote = () => (lastTid ? ` [intuit_tid ${lastTid}]` : "");
async function call(what: string, url: string, init: RequestInit, ms = 25000) {
  const stop = new AbortController();
  const t = setTimeout(() => stop.abort(), ms);
  try {
    const r = await fetch(url, { ...init, signal: stop.signal });
    // Intuit's own id for the call (intuit_tid), logged with every call and
    // put on every refusal so Intuit support can find it (Intuit questionnaire, 21 Dec)
    lastTid = r.headers.get("intuit_tid") ?? "";
    console.log(`${what}: ${r.status}${lastTid ? ` intuit_tid=${lastTid}` : ""}`);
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
  if (!r.ok || !j.access_token) throw new Error(j.error === "invalid_grant"
    ? `QuickBooks has ended this connection (it expired or was disconnected in QuickBooks). Press Connect QuickBooks Again on tools.gidc.ca/quickbooks.${tidNote()}`
    : `QuickBooks refused the sign in (${r.status} ${j.error ?? ""})${tidNote()}`);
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
// Disconnect (Intuit questionnaire, 21 Dec): the tokens are revoked at Intuit
// and removed here, so nothing can reach QuickBooks until Connect again.
const REVOKE_URL = "https://developer.api.intuit.com/v2/oauth2/tokens/revoke";
async function disconnect() {
  const c = await connection();
  if (!c) return { disconnected: true, note: "Was not connected." };
  let revoked = false;
  try {
    const r = await call("intuit revoke", REVOKE_URL, { method: "POST",
      headers: { Authorization: basic(), Accept: "application/json", "Content-Type": "application/json" },
      body: JSON.stringify({ token: c.refresh_token }) });
    revoked = r.ok;
  } catch (_) { /* removed here either way */ }
  const r = await call("db delete connection", `${SB_URL}/rest/v1/qbo_connection?env=eq.${ENV}`, { method: "DELETE", headers: svc });
  if (!r.ok) throw new Error(`The connection could not be removed (${r.status}).`);
  return { disconnected: true, revoked };
}
async function qbo(c: { realm_id: string; access_token: string }, path: string) {
  const sep = path.includes("?") ? "&" : "?";
  const r = await call(`qbo ${path.slice(0, 40)}`, `${API}/v3/company/${c.realm_id}/${path}${sep}minorversion=${MINOR}`,
    { headers: { Authorization: `Bearer ${c.access_token}`, Accept: "application/json" } });
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(`QuickBooks read refused (${r.status}): ${JSON.stringify(j).slice(0, 300)}${tidNote()}`);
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
    throw new Error(`QuickBooks refused the ${entity} (${r.status}): ${e ? `${e.Message} ${e.Detail ?? ""}` : JSON.stringify(j).slice(0, 300)}${tidNote()}`);
  }
  return j;
}
async function qboPdf(c: Conn, invoiceId: string) {
  const r = await call("qbo pdf", `${API}/v3/company/${c.realm_id}/invoice/${invoiceId}/pdf?minorversion=${MINOR}`,
    { headers: { Authorization: `Bearer ${c.access_token}`, Accept: "application/pdf" } }, 40000);
  if (!r.ok) throw new Error(`QuickBooks would not print the invoice (${r.status})${tidNote()}`);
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
// "JUNker 5661" as the dealer typed it reads "Junker 5661"
const jobTitle = (po: string) => String(po ?? "").trim().toLowerCase().replace(/(^|\s)\S/g, (m) => m.toUpperCase());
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
  const project = cust ? await findProject(c, cust.Id, po) : null;
  // Test company only: stands in for the project the office would make, so
  // the sample shows "Dealer:Job" at the top like a real invoice.
  if (cust && opts.makeMissing && opts.address && ENV === "sandbox") {
    cust = (await qboPost(c, "customer", { Id: cust.Id, SyncToken: cust.SyncToken, sparse: true,
      CompanyName: rec.customer, BillAddr: opts.address, ShipAddr: opts.address })).Customer;
  }
  // Andrew 20 Dec: never make a customer or sub customer for a dealer's job,
  // not even in the TEST company; the invoice goes on the office's project
  // when it is there, else on the dealer
  const lines: any[] = [];
  for (const l of rec.lines ?? []) {
    let item = findItem(L, l.item);
    if (!item && opts.makeMissing && !opts.dryRun) {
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
    // Andrew 21 Dec: no projects, so the job name is printed on the invoice instead
    ...(po ? { CustomerMemo: { value: `Job: ${jobTitle(po)}` } } : {}),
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
      // real books: the number is given at send time from the shared run, so
      // only the TEST company checks the typed number
      const dup = rec.invoice_no && ENV === "sandbox" ? (await q1(c, `select Id from Invoice where DocNumber = '${esc(rec.invoice_no)}'`)).Invoice ?? [] : [];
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
      // real books: the next number of the shared run, put on the record too
      if (ENV === "production") body.DocNumber = await claimNumber(c);
      const inv = (await qboPost(c, "invoice", body)).Invoice;
      const upd = { qbo_id: inv.Id, qbo_env: ENV, qbo_doc: inv.DocNumber, ...(ENV === "production" && inv.DocNumber ? { invoice_no: inv.DocNumber } : {}), qbo_customer_ref: inv.CustomerRef?.value,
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

// ---- GIDC retail: the signed contract into an invoice ----------------------
// The Quotation Utility reads the invoice off the signed contract (job.data.qboInvoice:
// lines with the sheet's own names, the totals, the deposit). Here the names
// are matched to QuickBooks items the way the Contract to QuickBooks tool does.
const RETAIL_FIXED: Record<string, string> = {
  "Installation": "GMD Doors:Installation", "Paint": "GMD Doors:Paint", "Paint-Glass": "GMD Doors:Paint-Glass",
  "Door Disposal": "GMD Doors:Door Disposal", "Disposal": "GMD Doors:Door Disposal",
  "By Pass Door Track": "GMD Doors:By Pass Door Track", "Track/Rollers/Valance": "GMD Doors:By Pass Door Track",
  "Router & Stop": "GMD Doors:Router & Stop", "Router & Door Stop": "GMD Doors:Router & Stop",
  "Re-Rail": "GMD Doors:Rerail", "Re-Stile": "GMD Doors:Re Stile", "Astragal & Flush Bolt": "GMD Doors:Astragal",
  "4 5/8 FJ Jamb": "GMD Doors:Jamb/Trim", "6 5/8 FJ Jamb": "GMD Doors:Jamb/Trim",
  "Service Fee": "Service Fee", "Pocket Door EX": "GMD Doors:Pocket Door",
  "Finger Pull": "Hardware:Finger Pull", "Mag Catch": "Hardware:Mag Catch", "Hinge": "Hardware:Hinge",
  "Customer SPLY Hardware": "Hardware:Customer Supplied", "Customer Supplied": "Hardware:Customer Supplied",
  "Discount": "Discount", "Closet": "Closet", "Credit Card Fee": "Credit Card Fee",
  "Save The Tax Promotion": "Discount",          // Andrew 21 Dec: under the normal retail Discount item, its own description stays
  // the contract's Hardware box, by its row names
  "Mag": "Hardware:Mag Catch", "Bifold Knob": "Hardware:Bifold Knob", "Barn Door Trk": "GMD Doors:Barn Door Tracking",
  "Barn Door Handle": "Hardware:Barn Door Handle", "Pocket": "Hardware:Pocket Door Latch", "Pivot/Prm Bifold": "GMD Doors:Pivot",   // confirmed by Andrew 21 Dec
};
const RETAIL_DOOR: Record<string, string> = {
  "2 Panel True Shaker": "GMD Doors:2 Panel Shaker", "1 Lite Laminated": "GMD Doors:1 Lite Privacy",
  "2 Panel Roman Smooth": "GMD Doors:2 Panel Roman",
  "Flush": "GMD Doors:Flat Slab",                       // Andrew 21 Dec
};
type Look = Awaited<ReturnType<typeof lookups>>;
const leafOf = (x: any) => norm(String(x.FullyQualifiedName ?? x.Name).split(":").pop());
// Andrew 20 Dec: retail never takes a wholesale item (Discount is the plain Discount, not GMD-Wholesale:Discount)
const wholesale = (x: any) => /^gmd-wholesale(:|$)/i.test(String(x.FullyQualifiedName ?? ""));
function byLeaf(L: Look, leaf: string, under = "") {
  const n = norm(leaf);
  return L.items.find((x) => x.Active !== false && !wholesale(x) && leafOf(x) === n && (!under || norm(x.FullyQualifiedName).startsWith(norm(under) + ":"))) ?? null;
}
const exactItem = (L: Look, name: string) =>
  L.items.find((x) => x.Active !== false && norm(x.FullyQualifiedName) === norm(name)) ?? null;
// the QuickBooks name a contract line wants (the item may not be there yet)
function retailItemName(L: Look, l: any): string {
  const nm = String(l.name ?? "").trim();
  if (l.kind === "door") {
    if (/^gdl/i.test(l.product ?? "") || /glissade/i.test(nm)) {
      const t = /bi.?fold/i.test(l.doorType ?? "") ? "Bi-fold" : /mirror/i.test(nm) ? "Mirror By-Pass Set" : "Privacy ByPass Set";
      return `GDL Door Line:${t}`;
    }
    if (RETAIL_DOOR[nm]) return RETAIL_DOOR[nm];
    if (exactItem(L, `GMD Doors:${nm}`)) return `GMD Doors:${nm}`;
    return byLeaf(L, nm)?.FullyQualifiedName ?? `GMD Doors:${nm}`;
  }
  if (l.kind === "lever") {
    const model = nm.replace(/^[A-Za-z]\s*-\s*/, "").trim().split(/\s+/)[0] ?? "";
    const hit = model ? L.items.find((x) => x.Active !== false && norm(x.FullyQualifiedName).startsWith("hardware:") &&
      leafOf(x).split(" ")[0] === norm(model)) : null;
    return hit?.FullyQualifiedName ?? (model ? `Hardware:${model} Lever` : "Hardware:Miscellaneous Hardware");
  }
  if (RETAIL_FIXED[nm]) return RETAIL_FIXED[nm];
  if (exactItem(L, nm)) return nm;
  return byLeaf(L, nm)?.FullyQualifiedName ?? nm;
}
const STREET_END = /\s+(street|st|road|rd|avenue|ave|drive|dr|crescent|cres|court|crt|ct|boulevard|blvd|way|lane|ln|place|pl|circle|cir|trail|trl|terrace|terr|gate|parkway|pkwy|square|sq|grove|heights|hts|line|path|row|close|common|mews|green|hill)\.?$/i;
// "4259 Sagebrush Trail" sold in 2026 = "2026-4259 Sagebrush" (Andrew: year, then the address)
function retailProjectName(address: string, soldOn: string) {
  const a = String(address ?? "").split(",")[0].replace(/\s+(unit|suite|apt)\b.*$/i, "").trim();
  const m = a.match(/^(\d+[A-Za-z]?)\s+(.+)$/);
  const year = String(soldOn ?? "").slice(0, 4) || String(new Date().getFullYear());
  if (!m) return "";
  return `${year}-${m[1]} ${m[2].replace(STREET_END, "").trim()}`;
}
const fmt$ = (n: number) => "$" + money2(n).toLocaleString("en-CA", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const addDays = (d: string, n: number) => new Date(new Date(d + "T12:00:00Z").getTime() + n * 864e5).toISOString().slice(0, 10);

async function retailInvoiceBody(c: Conn, job: any, acc: any, inv: any, L: Look, opts: { makeMissing?: boolean; docNumber?: string; customerRef?: string; dryRun?: boolean } = {}) {
  const problems: string[] = [];
  // "karla" typed in Access reads "Karla"; a name already in capitals is left as typed
  const cap = (v: unknown) => String(v ?? "").trim().replace(/\s+/g, " ").replace(/(^|[\s'-])([a-z])/g, (_m, a, b) => a + b.toUpperCase());
  const first = cap(acc?.first_name), last = cap(acc?.last_name);
  const name = [first, last].filter(Boolean).join(" ") || String(job.data?.customer ?? "").trim();
  const email = String(acc?.email ?? job.data?.email ?? "").trim(), phone = String(acc?.phone ?? job.data?.phone ?? "").trim();
  const street = String(acc?.address ?? job.data?.address ?? "").trim(), city = String(acc?.city ?? job.data?.city ?? "").trim();
  const addr = { Line1: name, Line2: street, City: city, CountrySubDivisionCode: "ON", Country: "Canada" };
  const soldOn = String(acc?.sold_on ?? "").slice(0, 10) || new Date().toISOString().slice(0, 10);
  if (!name) problems.push("The job has no customer name.");
  // the customer: same email, else same name at the same street; else a new one
  // a change order on an invoice already made: the customer is the one it is on, never looked up or made again
  let cust: any = opts.customerRef ? { Id: opts.customerRef } : null;
  if (!cust && email) try { cust = (await q1(c, `select * from Customer where PrimaryEmailAddr = '${esc(email)}'`)).Customer?.find((x: any) => !x.Job) ?? null; } catch (_) { /* email query not offered */ }
  let display = name;
  if (!cust && name) {
    const same = await findCustomer(c, name);
    if (same && norm(same.BillAddr?.Line1 ?? "").includes(norm(street.split(" ")[0])) ) cust = same;
    else if (same) display = `${name} ${street.split(" ")[0]}`.trim();     // a different person with the same name
  }
  let created = false;
  if (!cust && name && opts.dryRun) {                // a preview makes nothing: the customer it would make
    cust = { Id: "", DisplayName: display, _new: true };
  } else if (!cust && name) {
    cust = (await qboPost(c, "customer", {
      DisplayName: display.slice(0, 100), GivenName: first.slice(0, 100) || undefined, FamilyName: last.slice(0, 100) || undefined,
      PrimaryEmailAddr: email ? { Address: email } : undefined, PrimaryPhone: phone ? { FreeFormNumber: phone } : undefined,
      BillAddr: { Line1: street, City: city, CountrySubDivisionCode: "ON", Country: "Canada" },
      ShipAddr: { Line1: street, City: city, CountrySubDivisionCode: "ON", Country: "Canada" },
      CurrencyRef: { value: "CAD" },
    })).Customer;
    created = true;
  }
  // the project the office makes by hand; the TEST company gets a stand in
  const projectName = retailProjectName(street, soldOn);
  // the office's project, when it is there (no stand in sub customers: Andrew 20 Dec)
  const project = cust?.Id && projectName && !opts.customerRef ? await findProject(c, cust.Id, projectName) : null;
  // tax: HST on everything sold; a status card job (5%) needs its own code
  const hst = inv.statusCard ? L.taxCodes.find((x) => /5\s*%|gst/i.test(x.Name) && !/zero|exempt/i.test(x.Name)) : findTax(L, "H");
  if (!hst) problems.push(inv.statusCard ? "No 5% tax code for a Status Card job in QuickBooks." : 'The tax code "HST ON" is not in QuickBooks.');
  const exempt = findTax(L, "E");
  const lines: any[] = [];
  const want = [...(inv.lines ?? [])];
  const sumLines = money2(want.reduce((a: number, l: any) => a + (Number(l.amount) || 0), 0));
  // every line of the contract must be on the invoice: the lines add up to the contract's price
  const wantSum = money2(inv.saveTax ? inv.beforePromo : inv.sub);
  if (Math.abs(sumLines - wantSum) > 0.02)
    problems.push(`The invoice lines come to ${fmt$(sumLines)} but the contract comes to ${fmt$(wantSum)} before tax. Something on the contract has no line.`);
  if (inv.saveTax) {
    const promo = money2(Number(inv.sub) - sumLines);
    if (promo < 0) want.push({ kind: "promo", name: "Save The Tax Promotion", desc: "Save The Tax Promotion (We Pay The HST)", qty: 1, rate: promo, amount: promo });
  }
  if (Number(inv.fee) > 0) want.push({ kind: "fee", name: "Credit Card Fee", desc: "Credit Card Fee", qty: 1, rate: inv.fee, amount: inv.fee, untaxed: true });
  for (const l of want) {
    const iname = retailItemName(L, l);
    let item = exactItem(L, iname);
    if (!item && opts.makeMissing) {
      const acct = (await q1(c, "select * from Account where AccountType = 'Income' maxresults 1")).Account?.[0];
      item = (await qboPost(c, "item", { Name: iname.slice(0, 100), Type: "Service", IncomeAccountRef: { value: acct.Id } })).Item;
      L.items.push(item);
    }
    if (!item) { problems.push(`The item "${iname}" is not in QuickBooks (for "${l.desc}").`); continue; }
    const tax = l.untaxed ? exempt : hst;
    lines.push({
      DetailType: "SalesItemLineDetail", Amount: money2(l.amount), Description: String(l.desc ?? "").slice(0, 4000),
      SalesItemLineDetail: { ItemRef: { value: item.Id }, Qty: Number(l.qty) || 1, UnitPrice: Number(l.rate) || 0,
        TaxCodeRef: tax ? { value: tax.Id } : undefined, ServiceDate: undefined },
    });
  }
  if (!lines.length) problems.push("The contract has no priced lines.");
  let memo = "";
  if (inv.saveTax && inv.beforePromo) {
    const before = money2(inv.beforePromo), t = Number(inv.taxRate) || 0.13, regTax = money2(before * t);
    memo = ["Save The Tax Promotion", `Regular Price Before Tax: ${fmt$(before)}`, `Regular HST (${Math.round(t * 100)}%): ${fmt$(regTax)}`,
      `Regular Total: ${fmt$(before + regTax)}`, `Your Price With Save The Tax: ${fmt$(inv.grand)} Including HST`,
      `You Save: ${fmt$(money2(before + regTax + Number(inv.fee || 0) - inv.grand))}`].join("\n");
  }
  if (problems.length) throw new Error(problems.join(" "));
  const body: any = {
    CustomerRef: { value: (project ?? cust).Id }, CurrencyRef: { value: "CAD" }, GlobalTaxCalculation: "TaxExcluded",
    TxnDate: soldOn, DueDate: addDays(soldOn, 56),                    // Andrew: 8 weeks from the sale, then the install date
    Line: lines, BillAddr: addr, ShipAddr: addr,
    PrivateNote: `GIDC Quotation Utility job ${job.id}, Access job ${job.access_order_no ?? ""}, Option ${inv.opt ?? "A"}.`.slice(0, 4000),
    CustomerMemo: memo ? { value: memo.slice(0, 1000) } : undefined,
    BillEmail: email ? { Address: email } : undefined,
  };
  if (opts.docNumber) body.DocNumber = opts.docNumber;
  if (Number(inv.deposit) > 0) body.Deposit = money2(inv.deposit);
  return { body, cust, project, projectName, created };
}

// TEST company only: the deposit box is off there, and it needs an account
const depositNotes: string[] = [];
async function sandboxDeposit(c: Conn) {
  try {
    const pr = (await q1(c, "select * from Preferences")).Preferences?.[0];
    depositNotes.push(`deposit box was ${pr?.SalesFormsPrefs?.AllowDeposit ? "on" : "off"}`);
    if (pr && !pr.SalesFormsPrefs?.AllowDeposit) {
      await qboPost(c, "preferences", { SyncToken: pr.SyncToken, sparse: true, SalesFormsPrefs: { AllowDeposit: true } });
      depositNotes.push("turned the deposit box on");
    }
  } catch (e) { depositNotes.push("could not turn the deposit box on: " + String((e as Error).message ?? e).slice(0, 300)); }
  const accts = (await q1(c, "select * from Account where AccountType in ('Bank', 'Other Current Asset')")).Account ?? [];
  return accts.find((a: any) => /undeposited/i.test(a.Name)) ?? accts.find((a: any) => a.AccountType === "Bank") ?? null;
}

async function testRetail(userId: string, jobId?: string, given?: any) {
  if (ENV !== "sandbox") throw new Error("Samples are only made in the test company.");
  const c = await accessToken();
  depositNotes.length = 0;
  const rows = await dbGet(jobId
    ? `jobs?id=eq.${encodeURIComponent(jobId)}&select=id,data,access_estimate_id,access_order_no`
    : "jobs?data->qboInvoice=not.is.null&select=id,data,access_estimate_id,access_order_no&order=updated.desc&limit=1");
  const job = rows[0];
  if (!job) throw new Error("No job to copy. Press QuickBooks Invoice on a sold job in the Quotation Utility.");
  const inv = given ?? job.data?.qboInvoice;
  if (!inv || !Array.isArray(inv.lines)) throw new Error("This job's invoice is not worked out yet. Press QuickBooks Invoice on the job in the Quotation Utility.");
  const acc = job.access_estimate_id ? (await dbGet(`access_customers?estimate_id=eq.${job.access_estimate_id}&select=*`))[0] : null;
  const run: Record<string, unknown> = { env: ENV, kind: "retail", ran_by: userId,
    source: { job_id: job.id, order_no: job.access_order_no, sold_on: acc?.sold_on ?? null, invoice: inv } };
  try {
    const L = await lookups(c);
    const base = `T${job.access_order_no ?? job.id.slice(0, 8)}`;
    const prior = (await q1(c, `select Id from Invoice where DocNumber like '${esc(base)}%'`)).Invoice ?? [];
    const docNumber = prior.length ? `${base}.${prior.length + 1}` : base;
    const { body, project, projectName, created } = await retailInvoiceBody(c, job, acc, inv, L, { makeMissing: true, docNumber });
    if (body.Deposit) { const a = await sandboxDeposit(c); if (a) body.DepositToAccountRef = { value: a.Id }; else delete body.Deposit; }
    run.sent = body;
    let made: any;
    try { made = (await qboPost(c, "invoice", body)).Invoice; }
    catch (e) {
      if (!body.Deposit) throw e;
      depositNotes.push("invoice refused with the deposit: " + String((e as Error).message ?? e).slice(0, 500));   // the sample still shows, without it
      delete body.Deposit; delete body.DepositToAccountRef;
      made = (await qboPost(c, "invoice", body)).Invoice;
    }
    const onInv = (await q1(c, `select * from Customer where Id = '${made.CustomerRef?.value}'`)).Customer?.[0];
    run.result = { id: made.Id, doc: made.DocNumber, total: made.TotalAmt, tax: made.TxnTaxDetail?.TotalTax ?? null,
      deposit: made.Deposit ?? null, balance: made.Balance, due: made.DueDate, heading: onInv?.FullyQualifiedName ?? null,
      new_customer: created, project: project?.DisplayName ?? null, expected_project: projectName,
      contract: { sub: inv.sub, tax: inv.tax, grand: inv.grand, deposit: inv.deposit },
      matches_contract: Math.abs(Number(made.TotalAmt) - Number(inv.grand)) < 0.02, deposit_notes: [...depositNotes] };
    run.pdf_b64 = await qboPdf(c, made.Id);
    // kept like a real one, so the hand over to the project can be tried
    await dbWrite("POST", "qbo_retail_invoices?on_conflict=env,job_id", {
      env: ENV, job_id: job.id, order_no: job.access_order_no, qbo_id: made.Id, doc: made.DocNumber,
      customer_ref: project ? (onInv?.ParentRef?.value ?? null) : made.CustomerRef?.value, customer_name: made.CustomerRef?.name,
      project_name: projectName || null, project_ref: project?.Id ?? null, moved_at: project ? new Date().toISOString() : null,
      total: made.TotalAmt, invoice: inv, sent_by: /^0{8}-/.test(userId) ? null : userId, error: null,
    }, "resolution=merge-duplicates,return=minimal");
  } catch (e) {
    run.error = String((e as Error).message ?? e);
  }
  await dbWrite("POST", "qbo_test_runs", run);
  return { ...run, pdf_b64: run.pdf_b64 ? "(kept)" : null };
}

// ---- GIDC retail for real: one invoice per sold job (Andrew 20 and 21 Dec) ---
// The invoice of the signed contract (job.data.qboInvoice, or sent by the
// Quotation Utility's catch up) goes in once; qbo_retail_invoices remembers it.
// ---- has this job been invoiced already, by hand? (Andrew 22 Dec) -----------
// Many sold jobs were invoiced by the office before this tool. Before a retail
// invoice is made (button, Catch Up or the automatic run), QuickBooks is
// searched for a customer with the same email, the same name, the same street
// address, or the job's project; any invoice of theirs dated from 60 days
// before the sale on is shown, and nothing is made unless an admin says so.
let custCache: { at: number; list: any[] } | null = null;
async function allCustomers(c: Conn) {
  if (custCache && Date.now() - custCache.at < 10 * 60 * 1000) return custCache.list;
  custCache = { at: Date.now(), list: await queryAll(c, "Customer") };
  return custCache.list;
}
async function earlierInvoices(c: Conn, job: any, acc: any) {
  const first = String(acc?.first_name ?? "").trim(), last = String(acc?.last_name ?? "").trim();
  const name = norm([first, last].filter(Boolean).join(" ") || job.data?.customer || "");
  const email = norm(acc?.email ?? job.data?.email ?? "");
  const street = String(acc?.address ?? job.data?.address ?? "").split(",")[0].trim();
  const m = street.match(/^(\d+[A-Za-z]?)\s+(\S+)/);
  const addrKey = m ? norm(`${m[1]} ${m[2]}`) : "";
  const soldOn = String(acc?.sold_on ?? "").slice(0, 10) || new Date().toISOString().slice(0, 10);
  const projectName = norm(retailProjectName(street, soldOn));
  const all = await allCustomers(c);
  const why = new Map<string, string>();
  for (const x of all) {
    const reasons: string[] = [];
    if (email && norm(x.PrimaryEmailAddr?.Address) === email) reasons.push("same email");
    if (name && (norm(x.DisplayName) === name || norm(`${x.GivenName ?? ""} ${x.FamilyName ?? ""}`) === name)) reasons.push("same name");
    if (addrKey && [x.BillAddr?.Line1, x.BillAddr?.Line2, x.ShipAddr?.Line1, x.ShipAddr?.Line2].some((l) => norm(l).startsWith(addrKey))) reasons.push("same street address");
    if (projectName && norm(x.DisplayName) === projectName) reasons.push("the job's project");
    if (reasons.length) why.set(String(x.Id), reasons.join(", "));
  }
  for (const x of all) if (x.ParentRef?.value && why.has(String(x.ParentRef.value)) && !why.has(String(x.Id)))
    why.set(String(x.Id), why.get(String(x.ParentRef.value))! + " (its project)");
  const ids = [...why.keys()];
  if (!ids.length) return [];
  const from = addDays(soldOn, -60), out: any[] = [];
  for (let i = 0; i < ids.length; i += 30) {
    const list = ids.slice(i, i + 30).map((x) => `'${esc(x)}'`).join(",");
    const inv = (await q1(c, `select * from Invoice where CustomerRef in (${list}) and TxnDate >= '${from}'`)).Invoice ?? [];
    for (const v of inv) out.push({ doc: v.DocNumber ?? "", date: v.TxnDate, total: v.TotalAmt, currency: v.CurrencyRef?.value,
      customer: v.CustomerRef?.name ?? "", why: why.get(String(v.CustomerRef?.value)) ?? "" });
  }
  return out.sort((a, b) => String(b.date).localeCompare(String(a.date))).slice(0, 10);
}
const earlierWords = (list: any[]) => "Already invoiced in QuickBooks? " + list.map((x) =>
  `#${x.doc} ${x.date} ${fmt$(x.total)} ${x.customer} (${x.why})`).join("; ") + ".";

// The QuickBooks Invoice button shows this before anything is made.
async function retailPreview(jobId: string, given?: any) {
  const job = (await dbGet(`jobs?id=eq.${encodeURIComponent(jobId)}&select=id,data,access_estimate_id,access_order_no`))[0];
  if (!job) throw new Error("That job is not there.");
  const acc = job.access_estimate_id ? (await dbGet(`access_customers?estimate_id=eq.${job.access_estimate_id}&select=*`))[0] : null;
  const inv = given ?? job.data?.qboInvoice;
  if (!inv || !Array.isArray(inv.lines)) throw new Error("The invoice is not worked out yet.");
  const done = (await dbGet(`qbo_retail_invoices?env=eq.${ENV}&job_id=eq.${encodeURIComponent(jobId)}&select=doc,qbo_id`))[0];
  const c = await accessToken();
  const L = await lookups(c);
  const out: Record<string, unknown> = { env: ENV, sold: Boolean(acc?.sold_on), already: done?.qbo_id ? done.doc : null };
  try {
    const { body, cust, project, projectName } = await retailInvoiceBody(c, job, acc, inv, L, { dryRun: true });
    const itemName = new Map(L.items.map((x: any) => [String(x.Id), x.FullyQualifiedName ?? x.Name]));
    const taxName = new Map(L.taxCodes.map((x: any) => [String(x.Id), x.Name]));
    Object.assign(out, {
      customer: cust?.DisplayName ?? "", new_customer: Boolean(cust?._new), project: project?.FullyQualifiedName ?? null, project_to_make: project ? null : projectName,
      date: body.TxnDate, due: body.DueDate, email: body.BillEmail?.Address ?? "", deposit: body.Deposit ?? 0, message: body.CustomerMemo?.value ?? "",
      lines: body.Line.map((l: any) => ({ item: itemName.get(String(l.SalesItemLineDetail.ItemRef.value)) ?? "", desc: l.Description, qty: l.SalesItemLineDetail.Qty,
        rate: l.SalesItemLineDetail.UnitPrice, amount: l.Amount, tax: taxName.get(String(l.SalesItemLineDetail.TaxCodeRef?.value)) ?? "" })),
      sub: inv.sub, tax: inv.tax, grand: inv.grand,
      number: ENV === "production" ? String((await nextNumber()).next) : `T${job.access_order_no ?? ""}`,
    });
  } catch (e) { out.problem = String((e as Error).message ?? e); }
  out.earlier = acc ? await earlierInvoices(c, job, acc) : [];
  return out;
}

// ---- invoice PDFs into the customer's order folder (Andrew 24 Dec) ---------
// Every GIDC retail (CAD) invoice, the office's hand made ones too, is matched
// to its Access order and kept as QuickBooks prints it: in Storage (the
// installer app) and, through the server program, in the order folder named
// "Invoice <number> - <Access order> <Last>.pdf". Read only in QuickBooks.
const BUCKET = "order-invoices";
const houseNos = (...lines: unknown[]) => {
  const out = new Set<string>();
  for (const l of lines) {
    const t = String(l ?? "");
    const pm = t.match(/^\d{4}-(\d+[A-Za-z]?)\s/);           // a project "2026-228 St George"
    if (pm) out.add(pm[1].toLowerCase());
    const m = t.trim().match(/^(\d+[A-Za-z]?)\s+\S/);
    if (m) out.add(m[1].toLowerCase());
  }
  return out;
};
const lastWord = (s: unknown) => norm(String(s ?? "").replace(/\s+\d.*$/, "")).split(" ").filter(Boolean).pop() ?? "";
const safeName = (s: string) => s.replace(/[\\/:*?"<>|]+/g, " ").replace(/\s+/g, " ").trim();
async function soldOrders(from: string) {
  const since = addDays(from, -150);
  return await dbGet(`access_customers?sold_on=gte.${since}&order_no=not.is.null&select=estimate_id,order_id,order_no,first_name,last_name,address,email,sold_on`);
}
function matchInvoice(inv: any, byId: Map<string, any>, sold: any[], toolMade: Map<string, string>) {
  const fromTool = toolMade.get(String(inv.Id));
  if (fromTool) {
    const a = sold.filter((x) => String(x.order_no) === fromTool);
    if (a.length === 1) return { order: a[0], note: "made by this tool" };
  }
  const cust = byId.get(String(inv.CustomerRef?.value)) ?? null;
  const parent = cust?.ParentRef?.value ? byId.get(String(cust.ParentRef.value)) ?? null : null;
  const who = parent ?? cust;
  const emails = new Set([inv.BillEmail?.Address, who?.PrimaryEmailAddr?.Address, cust?.PrimaryEmailAddr?.Address].map(norm).filter(Boolean));
  const lasts = new Set([who?.FamilyName, lastWord(who?.DisplayName), lastWord(inv.CustomerRef?.name?.split(":")[0])].map(norm).filter(Boolean));
  const nos = houseNos(inv.ShipAddr?.Line1, inv.ShipAddr?.Line2, inv.BillAddr?.Line1, inv.BillAddr?.Line2, inv.BillAddr?.Line3,
    who?.BillAddr?.Line1, who?.ShipAddr?.Line1, cust?.Job ? cust.DisplayName : "");
  const day = String(inv.TxnDate ?? "");
  const near = sold.filter((a) => a.sold_on >= addDays(day, -150) && a.sold_on <= addDays(day, 30));
  const byEmail = near.filter((a) => a.email && emails.has(norm(a.email)));
  const byNameHouse = near.filter((a) => lasts.has(norm(a.last_name)) && [...houseNos(a.address)].some((n) => nos.has(n)));
  const both = byEmail.filter((a) => byNameHouse.includes(a));
  const pick = both.length === 1 ? both : byNameHouse.length === 1 ? byNameHouse : byEmail.length === 1 && !byNameHouse.length ? byEmail : [];
  if (pick.length === 1) return { order: pick[0], note: both.length ? "same email, name and house number" : byNameHouse.length ? "same name and house number" : "same email" };
  const seen = [...new Set([...byEmail, ...byNameHouse].map((a) => a.order_no))];
  return { order: null, note: seen.length > 1 ? `more than one Access order fits (${seen.join(", ")})` : "no Access order fits (name, house number or email)" };
}
async function storagePut(path: string, b64: string) {
  const bin = atob(b64), u = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i);
  const r = await call("storage put", `${SB_URL}/storage/v1/object/${BUCKET}/${path}`, { method: "POST",
    headers: { apikey: SB_SERVICE, Authorization: `Bearer ${SB_SERVICE}`, "Content-Type": "application/pdf", "x-upsert": "true" }, body: u }, 40000);
  if (!r.ok) throw new Error(`Storage refused the PDF (${r.status}). Is sql/order-invoices.sql installed?`);
}
async function storageLink(path: string) {
  const r = await call("storage sign", `${SB_URL}/storage/v1/object/sign/${BUCKET}/${path}`, { method: "POST", headers: svc, body: JSON.stringify({ expiresIn: 1800 }) });
  const j = await r.json().catch(() => ({}));
  if (!r.ok || !j.signedURL) return null;
  return `${SB_URL}/storage/v1${j.signedURL}`;
}
// last name for the file: Access first, else the QuickBooks customer's last word ("Marie Alvina Payne:2026-2372 Bruswick" = Payne)
const fileLast = (a: any, inv: any) => safeName(String(a?.last_name ?? "").trim()) ||
  safeName(String(inv.CustomerRef?.name ?? "").split(":")[0].trim().split(/\s+/).pop() ?? "") || "Customer";
async function keepInvoice(c: Conn, inv: any, m: { order: any; note: string }) {
  const base = { qbo_id: String(inv.Id), qbo_number: inv.DocNumber ?? "", customer: inv.CustomerRef?.name ?? "", total: inv.TotalAmt,
    balance: inv.Balance, qbo_updated: inv.MetaData?.LastUpdatedTime ?? null, match_note: m.note };
  if (!m.order) {
    await dbWrite("POST", "order_invoices?on_conflict=qbo_id", { ...base, access_order_id: null, order_no: null }, "resolution=merge-duplicates,return=minimal");
    return { doc: inv.DocNumber, matched: false, note: m.note };
  }
  const a = m.order, last = fileLast(a, inv);
  const fileName = safeName(`Invoice ${inv.DocNumber ?? inv.Id} - ${a.order_no} ${last}`) + ".pdf";
  const path = `${a.order_no}/${inv.Id}.pdf`;
  await storagePut(path, await qboPdf(c, inv.Id));
  await dbWrite("POST", "order_invoices?on_conflict=qbo_id", { ...base, access_order_id: a.order_id ?? null, order_no: String(a.order_no),
    first_name: a.first_name ?? null, last_name: a.last_name ?? null, sold_on: a.sold_on ?? null, file_name: fileName, storage_path: path,
    saved_at: new Date().toISOString(), filed_at: null, file_problem: null }, "resolution=merge-duplicates,return=minimal");
  return { doc: inv.DocNumber, matched: true, order: a.order_no, file: fileName };
}
async function pdfSync() {
  const st = (await dbGet(`qbo_settings?env=eq.${ENV}&select=pdf_from`))[0];
  const from = String(st?.pdf_from ?? "2026-11-01").slice(0, 10);
  const state = (await dbGet(`qbo_pdf_state?env=eq.${ENV}&select=*`))[0] ?? {};
  const c = await accessToken();
  const cursor = state.cursor_at ? new Date(state.cursor_at).toISOString() : `${from}T00:00:00Z`;
  const fresh = ((await q1(c, `select * from Invoice where MetaData.LastUpdatedTime >= '${cursor}' orderby MetaData.LastUpdatedTime maxresults 60`)).Invoice ?? []);
  const have = new Map<string, string>();
  if (fresh.length) for (const r of await dbGet(`order_invoices?qbo_id=in.(${fresh.map((x: any) => `"${x.Id}"`).join(",")})&select=qbo_id,qbo_updated`))
    have.set(r.qbo_id, r.qbo_updated ? new Date(r.qbo_updated).toISOString() : "");
  const todo = fresh.filter((x: any) => x.CurrencyRef?.value === "CAD" && String(x.TxnDate) >= from &&
    have.get(String(x.Id)) !== new Date(x.MetaData?.LastUpdatedTime ?? 0).toISOString());
  // the install morning: this day's installs get their invoice saved again, balance current
  const today = new Date().toLocaleDateString("en-CA", { timeZone: "America/Toronto" });
  const hour = Number(new Date().toLocaleString("en-US", { timeZone: "America/Toronto", hour: "numeric", hour12: false }));
  const morning: any[] = [];
  if (hour >= 5 && hour < 10 && state.morning_done !== today) {
    const orders = (await dbGet(`production_board_installs?kind=eq.Install&starts_at=gte.${today}T00:00:00&starts_at=lt.${addDays(today, 1)}T00:00:00&select=order_no`))
      .map((x: any) => String(x.order_no)).filter(Boolean);
    if (orders.length) for (const r of await dbGet(`order_invoices?order_no=in.(${orders.map((o: string) => `"${o}"`).join(",")})&select=qbo_id`))
      if (!todo.some((x: any) => String(x.Id) === r.qbo_id)) morning.push(r.qbo_id);
  }
  const out: any[] = [], failed: any[] = [];
  if (todo.length || morning.length) {
    const byId = new Map((await allCustomers(c)).map((x: any) => [String(x.Id), x]));
    const sold = await soldOrders(from);
    const toolMade = new Map((await dbGet(`qbo_retail_invoices?env=eq.${ENV}&qbo_id=not.is.null&select=qbo_id,order_no`)).map((x: any) => [String(x.qbo_id), String(x.order_no ?? "")]));
    for (const inv of todo.slice(0, 20)) {
      try { out.push(await keepInvoice(c, inv, matchInvoice(inv, byId, sold, toolMade))); }
      catch (e) { failed.push({ doc: inv.DocNumber, why: String((e as Error).message ?? e).slice(0, 300) }); }
    }
    for (const id of morning.slice(0, 20)) {
      try { const inv = (await qbo(c, `invoice/${id}`)).Invoice; out.push({ ...(await keepInvoice(c, inv, matchInvoice(inv, byId, sold, toolMade))), morning: true }); }
      catch (e) { failed.push({ id, why: String((e as Error).message ?? e).slice(0, 300) }); }
    }
  }
  // the cursor moves past what was done; an invoice that failed is tried again next run
  const doneUpTo = failed.length ? null : (todo.length > 20 ? todo[19] : fresh[fresh.length - 1])?.MetaData?.LastUpdatedTime;
  await dbWrite("POST", "qbo_pdf_state?on_conflict=env", { env: ENV, ...(doneUpTo ? { cursor_at: doneUpTo } : {}),
    ...(morning.length || (hour >= 5 && hour < 10) ? { morning_done: today } : {}), last_run: new Date().toISOString(),
    last_result: { saved: out.length, failed } }, "resolution=merge-duplicates,return=minimal");
  // what the server still has to put in the order folders
  const due = await dbGet("order_invoices?filed_at=is.null&storage_path=not.is.null&access_order_id=not.is.null&select=qbo_id,order_no,first_name,last_name,sold_on,file_name,storage_path&order=saved_at.asc&limit=25");
  const to_file = [];
  for (const d of due) to_file.push({ ...d, url: await storageLink(d.storage_path) });
  return { env: ENV, saved: out, failed, to_file };
}
async function pdfFiled(results: any[]) {
  let n = 0;
  for (const r of (results ?? []).slice(0, 50)) {
    const id = String(r.qbo_id ?? "");
    if (!/^\d+$/.test(id)) continue;
    await dbWrite("PATCH", `order_invoices?qbo_id=eq.${id}`, r.folder_path
      ? { folder_path: String(r.folder_path).slice(0, 500), filed_at: new Date().toISOString(), file_problem: null }
      : { file_problem: String(r.problem ?? "not filed").slice(0, 500), filed_at: new Date().toISOString() });
    n++;
  }
  return { recorded: n };
}
// Admins and the install Action: what would be saved, writing nothing but one
// sample PDF into qbo_test_runs to look at.
async function pdfPreview(userId: string) {
  const st = (await dbGet(`qbo_settings?env=eq.${ENV}&select=pdf_from`))[0];
  const from = String(st?.pdf_from ?? "2026-11-01").slice(0, 10);
  const c = await accessToken();
  const recent = ((await q1(c, `select * from Invoice where TxnDate >= '${from}' orderby TxnDate desc maxresults 300`)).Invoice ?? [])
    .filter((x: any) => x.CurrencyRef?.value === "CAD");
  const byId = new Map((await allCustomers(c)).map((x: any) => [String(x.Id), x]));
  const sold = await soldOrders(from);
  const toolMade = new Map((await dbGet(`qbo_retail_invoices?env=eq.${ENV}&qbo_id=not.is.null&select=qbo_id,order_no`)).map((x: any) => [String(x.qbo_id), String(x.order_no ?? "")]));
  const rows = recent.map((inv: any) => {
    const m = matchInvoice(inv, byId, sold, toolMade);
    const last = m.order ? fileLast(m.order, inv) : "";
    return { id: inv.Id, doc: inv.DocNumber, date: inv.TxnDate, customer: inv.CustomerRef?.name, total: inv.TotalAmt, balance: inv.Balance,
      order: m.order?.order_no ?? null, file: m.order ? safeName(`Invoice ${inv.DocNumber ?? inv.Id} - ${m.order.order_no} ${last}`) + ".pdf" : null, note: m.note };
  });
  const sample = rows.find((r: any) => r.order);
  if (sample) await dbWrite("POST", "qbo_test_runs", { env: ENV, kind: "invoice_pdf", ran_by: userId,
    source: { doc: sample.doc, order: sample.order, file: sample.file }, pdf_b64: await qboPdf(c, sample.id) }).catch(() => {});
  return { env: ENV, from, count: rows.length, matched: rows.filter((r: any) => r.order).length, sample: sample?.file ?? null,
    unmatched: rows.filter((r: any) => !r.order), matched_list: rows.filter((r: any) => r.order).map((r: any) => `${r.file} (${r.note})`) };
}

// Andrew 21 Dec: retail and dealer invoices share ONE run of numbers ("dealer
// invoice numbers should follow in succession with the retail invoices"). The
// floor is the highest plain number in QuickBooks plus one; the database hands
// numbers out under a lock so two made at once never share one.
async function highestNumber(c: Conn) {
  const recent = (await q1(c, "select * from Invoice orderby MetaData.CreateTime desc maxresults 300")).Invoice ?? [];
  const nos = recent.map((x: any) => String(x.DocNumber ?? "")).filter((x: string) => /^\d{1,9}$/.test(x)).map(Number);
  if (!nos.length) throw new Error("No numbered invoice found in QuickBooks to follow on from.");
  return Math.max(...nos);
}
async function claimNumber(c: Conn) {
  const floor = (await highestNumber(c)) + 1;
  const r = await call("db claim number", `${SB_URL}/rest/v1/rpc/qbo_claim_numbers`, { method: "POST", headers: svc,
    body: JSON.stringify({ p_env: ENV, p_floor: floor, p_count: 1 }) });
  if (!r.ok) throw new Error(`The next invoice number could not be taken (${r.status}). Is sql/qbo-connect.sql installed?`);
  return String(await r.json());
}
async function nextNumber() {
  const c = await accessToken();
  const floor = (await highestNumber(c)) + 1;
  const row = (await dbGet(`qbo_numbers?env=eq.${ENV}&select=last_no`))[0];
  return { next: Math.max(floor, Number(row?.last_no ?? 0) + 1) };
}
async function retailSend(userId: string, jobId: string, given?: any, force = false) {
  if (!jobId) throw new Error("Which job?");
  const done = (await dbGet(`qbo_retail_invoices?env=eq.${ENV}&job_id=eq.${encodeURIComponent(jobId)}&select=*`))[0];
  if (done?.qbo_id) return { job_id: jobId, ok: true, already: true, doc: done.doc, total: done.total };
  const job = (await dbGet(`jobs?id=eq.${encodeURIComponent(jobId)}&select=id,data,access_estimate_id,access_order_no`))[0];
  if (!job) throw new Error("That job is not there.");
  const acc = job.access_estimate_id ? (await dbGet(`access_customers?estimate_id=eq.${job.access_estimate_id}&select=*`))[0] : null;
  if (!acc?.sold_on) throw new Error("Access does not show this job as sold yet.");
  const inv = given ?? job.data?.qboInvoice;
  if (!inv || !Array.isArray(inv.lines)) throw new Error("The invoice is not worked out yet. Open the job in the Quotation Utility and press QuickBooks Invoice.");
  const c = await accessToken();
  const record = (x: Record<string, unknown>) => dbWrite("POST", "qbo_retail_invoices?on_conflict=env,job_id",
    { env: ENV, job_id: job.id, order_no: job.access_order_no, invoice: inv, sent_by: /^0{8}-/.test(userId) ? null : userId, ...x },
    "resolution=merge-duplicates,return=minimal");
  // never twice: an invoice the office made by hand stops it unless an admin says go
  if (!force) {
    const earlier = await earlierInvoices(c, job, acc);
    if (earlier.length) {
      const m = earlierWords(earlier);
      await record({ error: m.slice(0, 1000) });
      return { job_id: jobId, ok: false, problem: m, earlier };
    }
  }
  try {
    const L = await lookups(c);
    let docNumber: string | undefined;
    if (ENV === "production") docNumber = await claimNumber(c);
    if (ENV === "sandbox") {            // test numbers never take one the real books will want
      const base = `T${job.access_order_no ?? job.id.slice(0, 8)}`;
      const prior = (await q1(c, `select Id from Invoice where DocNumber like '${esc(base)}%'`)).Invoice ?? [];
      docNumber = prior.length ? `${base}.${prior.length + 1}` : base;
    }
    const { body, project, projectName } = await retailInvoiceBody(c, job, acc, inv, L, { makeMissing: ENV === "sandbox", docNumber });
    let note: string | null = null;
    if (body.Deposit) {
      const a = ENV === "sandbox" ? await sandboxDeposit(c)
        : ((await q1(c, "select * from Account where AccountType = 'Other Current Asset'")).Account ?? []).find((x: any) => /undeposited/i.test(x.Name)) ?? null;
      if (a) body.DepositToAccountRef = { value: a.Id };
    }
    let made: any;
    try { made = (await qboPost(c, "invoice", body)).Invoice; }
    catch (e) {
      if (!body.Deposit || ENV !== "sandbox") throw e;
      note = "Made without the deposit: the test company's deposit box is off.";
      delete body.Deposit; delete body.DepositToAccountRef;
      made = (await qboPost(c, "invoice", body)).Invoice;
    }
    const custId = project ? project.ParentRef?.value : made.CustomerRef?.value;
    await record({ qbo_id: made.Id, doc: made.DocNumber, customer_ref: custId ?? null, customer_name: made.CustomerRef?.name ?? null,
      project_name: projectName || null, project_ref: project?.Id ?? null, moved_at: project ? new Date().toISOString() : null,
      total: made.TotalAmt, error: note });
    return { job_id: jobId, ok: true, doc: made.DocNumber, total: made.TotalAmt, on_project: Boolean(project), project: projectName, note };
  } catch (e) {
    const m = String((e as Error).message ?? e);
    await record({ error: m.slice(0, 1000) });
    return { job_id: jobId, ok: false, problem: m };
  }
}

// Every run (the minute sync calls it): retail jobs sold since the switch on
// date get their invoice, and invoices move onto projects the office made.
async function autoRun() {
  const st = (await dbGet(`qbo_settings?env=eq.${ENV}&select=*`))[0];
  const conn = (await dbGet(`qbo_connection?env=eq.${ENV}&select=env`))[0];
  if (!conn) return { env: ENV, skipped: "QuickBooks is not connected." };
  const out: Record<string, unknown> = { env: ENV };
  if (st?.retail_auto && st?.retail_from) {
    const sold = await dbGet(`access_customers?sold_on=gte.${st.retail_from}&select=estimate_id`);
    const ids = sold.map((x: any) => x.estimate_id).filter(Boolean);
    const sent: unknown[] = [];
    if (ids.length) {
      const jobs = await dbGet(`jobs?access_estimate_id=in.(${ids.slice(0, 300).join(",")})&data->qboInvoice=not.is.null&select=id`);
      const have = new Set((await dbGet(`qbo_retail_invoices?env=eq.${ENV}&select=job_id,qbo_id,created_at,error`))
        .filter((r: any) => r.qbo_id || /^Already invoiced/.test(String(r.error ?? "")) ||   // a hand invoice found: never by itself
          Date.now() - new Date(r.created_at).getTime() < 864e5)   // a failure tries again next day
        .map((r: any) => r.job_id));
      for (const j of jobs.filter((x: any) => !have.has(x.id)).slice(0, 5)) sent.push(await retailSend("00000000-0000-0000-0000-000000000000", j.id));
    }
    out.retail = sent;
  } else out.retail = "off";
  out.projects = await moveToProjects();
  try { out.change_orders = await adjustRetail(); } catch (e) { out.change_orders = String((e as Error).message ?? e); }
  try { out.installs = await followInstalls(); } catch (e) { out.installs = String((e as Error).message ?? e); }
  return out;
}

// ---- the hand over to projects (Andrew 21 Dec) -------------------------------
// The office makes the project by hand in QuickBooks (dealer: "Junker 5661"
// under the dealer; retail: "2026-4259 Sagebrush" under the customer). Each run
// looks for it and moves the invoice onto it: the invoice's customer becomes the
// project. Nothing else on the invoice changes.
async function moveToProjects() {
  const since = new Date(Date.now() - 180 * 864e5).toISOString();
  const retail = await dbGet(`qbo_retail_invoices?env=eq.${ENV}&moved_at=is.null&qbo_id=not.is.null&project_name=not.is.null&created_at=gte.${since}&select=*`);
  const dealer = await dbGet(`dealer_invoices?qbo_env=eq.${ENV}&qbo_id=not.is.null&qbo_project=not.is.null&qbo_moved_at=is.null&voided_at=is.null&qbo_sent_at=gte.${since}&select=id,qbo_id,qbo_doc,qbo_customer_ref,qbo_project,customer`);
  if (!retail.length && !dealer.length) return { env: ENV, moved: [], waiting: [], failed: [] };   // nothing to ask QuickBooks
  const c = await accessToken();
  const jobs = await queryAll(c, "Customer", "Job = true");
  const findUnder = (parent: string, name: string) =>
    jobs.find((x: any) => x.ParentRef?.value === String(parent) && norm(x.DisplayName) === norm(name)) ?? null;
  const moved: unknown[] = [], waiting: unknown[] = [], failed: unknown[] = [];
  const move = async (qboId: string, project: any) => {
    const inv = (await qbo(c, `invoice/${qboId}`)).Invoice;
    if (inv.CustomerRef?.value === project.Id) return inv;
    return (await qboPost(c, "invoice", { Id: inv.Id, SyncToken: inv.SyncToken, sparse: true, CustomerRef: { value: project.Id } })).Invoice;
  };
  for (const r of retail) {
    const pr = findUnder(r.customer_ref, r.project_name);
    if (!pr) { waiting.push({ kind: "retail", doc: r.doc, customer: r.customer_name, project: r.project_name }); continue; }
    try {
      await move(r.qbo_id, pr);
      await dbWrite("PATCH", `qbo_retail_invoices?id=eq.${r.id}`, { project_ref: pr.Id, moved_at: new Date().toISOString(), error: null });
      moved.push({ kind: "retail", doc: r.doc, project: pr.FullyQualifiedName });
    } catch (e) { failed.push({ kind: "retail", doc: r.doc, why: String((e as Error).message ?? e).slice(0, 300) }); }
  }
  for (const d of dealer) {
    const pr = findUnder(d.qbo_customer_ref, d.qbo_project) ?? findUnder(d.qbo_customer_ref, jobTitle(d.qbo_project));
    if (!pr) { waiting.push({ kind: "dealer", doc: d.qbo_doc, customer: d.customer, project: jobTitle(d.qbo_project) }); continue; }
    try {
      await move(d.qbo_id, pr);
      await dbWrite("PATCH", `dealer_invoices?id=eq.${d.id}`, { qbo_project_ref: pr.Id, qbo_moved_at: new Date().toISOString() });
      moved.push({ kind: "dealer", doc: d.qbo_doc, project: pr.FullyQualifiedName });
    } catch (e) { failed.push({ kind: "dealer", doc: d.qbo_doc, why: String((e as Error).message ?? e).slice(0, 300) }); }
  }
  return { env: ENV, moved, waiting, failed };
}

// ---- TEST company only: can this app make a real QuickBooks Project? -------
const GQL = ENV === "production" ? "https://qb.api.intuit.com/graphql" : "https://qb-sandbox.api.intuit.com/graphql";
// ---- change orders: the signed contract changed after the invoice was made ----
// Andrew 20 Dec: a change order that moves the price adjusts the invoice. Not
// paid yet: the invoice's lines are put to the new contract (the deposit, the
// customer and the project stay). Paid already: nothing is touched; it is
// listed on the QuickBooks page for the office to credit or invoice the
// difference by hand (this tool only ever writes invoices and customers).
async function adjustRetail() {
  const since = new Date(Date.now() - 180 * 864e5).toISOString();
  const rows = await dbGet(`qbo_retail_invoices?env=eq.${ENV}&qbo_id=not.is.null&created_at=gte.${since}&select=id,job_id,qbo_id,doc,total,customer_ref,invoice,adjust_fp`);
  if (!rows.length) return { adjusted: [], by_hand: [], failed: [] };
  const jobs: any[] = [];
  for (let i = 0; i < rows.length; i += 100)
    jobs.push(...await dbGet(`jobs?id=in.(${rows.slice(i, i + 100).map((r: any) => encodeURIComponent(r.job_id)).join(",")})&select=id,access_estimate_id,access_order_no,qbo:data->qboInvoice`));
  const byId = new Map(jobs.map((j) => [j.id, j]));
  const changed = rows.filter((r: any) => {
    const now = byId.get(r.job_id)?.qbo;
    return now?.fp && r.invoice?.fp && now.fp !== r.invoice.fp && now.fp !== r.adjust_fp;
  });
  const adjusted: unknown[] = [], byHand: unknown[] = [], failed: unknown[] = [];
  if (!changed.length) return { adjusted, by_hand: byHand, failed };
  const c = await accessToken();
  const L = await lookups(c);
  for (const r of changed.slice(0, 5)) {
    const job = byId.get(r.job_id), inv = job.qbo;
    const same = JSON.stringify(inv.lines ?? []) === JSON.stringify(r.invoice.lines ?? []) && money2(inv.grand) === money2(r.invoice.grand);
    try {
      if (same) {                    // signed again with the same price (colour change): nothing on the invoice moves
        await dbWrite("PATCH", `qbo_retail_invoices?id=eq.${r.id}`, { invoice: inv, adjust_fp: inv.fp });
        continue;
      }
      const q = (await qbo(c, `invoice/${r.qbo_id}`)).Invoice;
      const paid = (q.LinkedTxn ?? []).some((t: any) => t.TxnType === "Payment");
      const was = money2(r.invoice.grand), now = money2(inv.grand);
      if (paid) {
        const note = `Change order after payment: the contract went from ${fmt$(was)} to ${fmt$(now)}. ` +
          (now > was ? "Make an extra invoice" : "Make a credit note") + ` for ${fmt$(Math.abs(now - was))} by hand.`;
        await dbWrite("PATCH", `qbo_retail_invoices?id=eq.${r.id}`, { adjust_note: note, adjust_fp: inv.fp });
        byHand.push({ doc: r.doc, note });
        continue;
      }
      const acc = job.access_estimate_id ? (await dbGet(`access_customers?estimate_id=eq.${job.access_estimate_id}&select=*`))[0] : null;
      const { body } = await retailInvoiceBody(c, { id: job.id, data: {}, access_order_no: job.access_order_no }, acc, inv, L,
        { makeMissing: ENV === "sandbox", customerRef: r.customer_ref ?? q.CustomerRef?.value });
      const upd = (await qboPost(c, "invoice", { Id: q.Id, SyncToken: q.SyncToken, sparse: true, Line: body.Line,
        CustomerMemo: body.CustomerMemo ?? { value: "" } })).Invoice;
      await dbWrite("PATCH", `qbo_retail_invoices?id=eq.${r.id}`, { invoice: inv, adjust_fp: inv.fp, total: upd.TotalAmt,
        adjusted_at: new Date().toISOString(), adjust_note: `Change order: invoice changed from ${fmt$(was)} to ${fmt$(now)}.`, error: null });
      adjusted.push({ doc: r.doc, was, now: upd.TotalAmt });
    } catch (e) {
      const m = String((e as Error).message ?? e).slice(0, 600);
      await dbWrite("PATCH", `qbo_retail_invoices?id=eq.${r.id}`, { adjust_note: "Change order not put on the invoice: " + m, adjust_fp: inv.fp });
      failed.push({ doc: r.doc, why: m });
    }
  }
  return { adjusted, by_hand: byHand, failed };
}

// ---- the due date follows the install date (Andrew 20 Dec) ----------------
// The production board sync brings the booked installs from Access (truck
// appointments and the order's Install Booked Date). Once one is booked for
// the order, the invoice falls due on the install day.
async function followInstalls() {
  const since = new Date(Date.now() - 180 * 864e5).toISOString();
  const rows = await dbGet(`qbo_retail_invoices?env=eq.${ENV}&qbo_id=not.is.null&order_no=not.is.null&created_at=gte.${since}&select=id,qbo_id,doc,order_no,due_on`);
  if (!rows.length) return { changed: [], failed: [] };
  const nos = [...new Set(rows.map((r: any) => String(r.order_no)))];
  const when = new Map<string, string>();
  for (let i = 0; i < nos.length; i += 100) {
    const list = nos.slice(i, i + 100).map((n) => `"${n.replace(/"/g, "")}"`).join(",");
    for (const a of await dbGet(`production_board_installs?kind=eq.Install&order_no=in.(${list})&select=order_no,starts_at`)) {
      const d = String(a.starts_at).slice(0, 10), k = String(a.order_no);
      if (!when.has(k) || d < when.get(k)!) when.set(k, d);
    }
    for (const b of await dbGet(`production_board_lines?install_date=not.is.null&order_no=in.(${list})&select=order_no,install_date`)) {
      const k = String(b.order_no);
      if (!when.has(k)) when.set(k, String(b.install_date).slice(0, 10));
    }
  }
  const todo = rows.filter((r: any) => when.has(String(r.order_no)) && when.get(String(r.order_no)) !== r.due_on);
  const changed: unknown[] = [], failed: unknown[] = [];
  if (!todo.length) return { changed, failed };
  const c = await accessToken();
  for (const r of todo.slice(0, 10)) {
    const day = when.get(String(r.order_no))!;
    try {
      const q = (await qbo(c, `invoice/${r.qbo_id}`)).Invoice;
      if (q.DueDate !== day && Number(q.Balance) > 0)
        await qboPost(c, "invoice", { Id: q.Id, SyncToken: q.SyncToken, sparse: true, DueDate: day });
      await dbWrite("PATCH", `qbo_retail_invoices?id=eq.${r.id}`, { due_on: day, install_on: day });
      changed.push({ doc: r.doc, due: day });
    } catch (e) { failed.push({ doc: r.doc, why: String((e as Error).message ?? e).slice(0, 300) }); }
  }
  return { changed, failed };
}

// ---- the QuickBooks page on the tools site ---------------------------------
// Read from the database only (no QuickBooks call): the switch, the projects
// the office still has to make (with the exact name), and what was made.
async function overview() {
  const st = (await dbGet(`qbo_settings?env=eq.${ENV}&select=*`))[0] ?? null;
  const since = new Date(Date.now() - 180 * 864e5).toISOString();
  const retail = await dbGet(`qbo_retail_invoices?env=eq.${ENV}&created_at=gte.${since}&select=id,job_id,order_no,qbo_id,doc,customer_name,project_name,moved_at,total,error,adjust_note,adjusted_at,due_on,created_at&order=created_at.desc&limit=200`);
  const dealer = await dbGet(`dealer_invoices?voided_at=is.null&or=(and(qbo_env.eq.${ENV},qbo_id.not.is.null),and(qbo_id.is.null,qbo_error.not.is.null))&created_at=gte.${since}&select=id,invoice_no,customer,pallet_name,qbo_id,qbo_doc,qbo_project,qbo_moved_at,qbo_error,total,currency,qbo_sent_at,created_at&order=created_at.desc&limit=200`).catch(() => []);
  const waiting = [
    ...retail.filter((r: any) => r.qbo_id && r.project_name && !r.moved_at)
      .map((r: any) => ({ kind: "GIDC", customer: r.customer_name, project: r.project_name, doc: r.doc, since: r.created_at })),
    ...dealer.filter((d: any) => d.qbo_id && d.qbo_project && !d.qbo_moved_at)
      .map((d: any) => ({ kind: "Dealer", customer: d.customer, project: jobTitle(d.qbo_project), doc: d.qbo_doc, since: d.qbo_sent_at })),
  ];
  return { env: ENV, settings: st, waiting, retail, dealer };
}
async function setAuto(on: unknown, from: unknown) {
  const day = typeof from === "string" && /^\d{4}-\d{2}-\d{2}$/.test(from) ? from : null;
  if (on === true && !day) throw new Error("Pick the first sold date to invoice.");
  await dbWrite("POST", "qbo_settings?on_conflict=env", { env: ENV, retail_auto: on === true, ...(day ? { retail_from: day } : {}), updated_at: new Date().toISOString() },
    "resolution=merge-duplicates,return=minimal");
  return { settings: (await dbGet(`qbo_settings?env=eq.${ENV}&select=*`))[0] };
}
async function invoicePdf(kind: string, id: string) {
  if (!/^[0-9a-f-]{36}$/i.test(id)) throw new Error("Which invoice?");
  const row = kind === "dealer"
    ? (await dbGet(`dealer_invoices?id=eq.${id}&qbo_env=eq.${ENV}&select=qbo_id`))[0]?.qbo_id
    : (await dbGet(`qbo_retail_invoices?id=eq.${id}&env=eq.${ENV}&select=qbo_id`))[0]?.qbo_id;
  if (!row) throw new Error("That invoice is not in QuickBooks.");
  return { pdf_b64: await qboPdf(await accessToken(), row) };
}

// TEST company only: the dealer portal's pallet invoices tried in the test
// company, numbered T and the invoice number, nothing recorded on the pallet.
async function testDealerRecords(userId: string, recs: any[]) {
  if (ENV !== "sandbox") throw new Error("Tries are only made in the test company.");
  const c = await accessToken();
  const L = await lookups(c);
  const out = [];
  for (const rec of (recs ?? []).slice(0, 20)) {
    const run: Record<string, unknown> = { env: ENV, kind: "dealer", ran_by: userId,
      source: { order_id: rec.order_id, invoice_no: rec.invoice_no, customer: rec.customer, lines: rec.lines, from: "portal" } };
    try {
      const base = `T${rec.invoice_no}`;
      const prior = (await q1(c, `select Id from Invoice where DocNumber like '${esc(base)}%'`)).Invoice ?? [];
      const no = prior.length ? `${base}.${prior.length + 1}` : base;
      const { body } = await dealerInvoiceBody(c, { ...rec, invoice_no: no }, L, { makeMissing: true });
      run.sent = body;
      const inv = (await qboPost(c, "invoice", body)).Invoice;
      run.result = { id: inv.Id, doc: inv.DocNumber, total: inv.TotalAmt, currency: inv.CurrencyRef?.value, customer: inv.CustomerRef?.name };
      run.pdf_b64 = await qboPdf(c, inv.Id);
      out.push({ order_id: rec.order_id, ok: true, doc: inv.DocNumber, total: inv.TotalAmt, currency: inv.CurrencyRef?.value, pdf_b64: run.pdf_b64 });
    } catch (e) {
      run.error = String((e as Error).message ?? e);
      out.push({ order_id: rec.order_id, ok: false, problem: run.error });
    }
    await dbWrite("POST", "qbo_test_runs", run).catch(() => {});
  }
  return { env: ENV, results: out };
}

async function testProject(userId: string) {
  if (ENV !== "sandbox") throw new Error("Samples are only made in the test company.");
  const c = await accessToken();
  const run: Record<string, unknown> = { env: ENV, kind: "project", ran_by: userId };
  try {
    const cust = await findCustomer(c, "Dave Weir") ?? (await q1(c, "select * from Customer where Job = false maxresults 1")).Customer?.[0];
    if (!cust) throw new Error("No customer in the test company to put a project under.");
    const name = `2026-4259 Sagebrush Test ${new Date().toISOString().slice(11, 16).replace(":", "")}`;
    const due = new Date(Date.now() + 56 * 864e5).toISOString();
    const query = `mutation { projectManagementCreateProject(input: { name: ${JSON.stringify(name)}, customer: { id: ${JSON.stringify(String(cust.Id))} }, account: { id: ${JSON.stringify(String(c.realm_id))} }, dueDate: ${JSON.stringify(due)}, status: OPEN }) { id name status customer { id } } }`;
    run.sent = { endpoint: GQL, query, customer: cust.DisplayName };
    const res = await call("QuickBooks GraphQL", GQL, { method: "POST",
      headers: { Authorization: `Bearer ${c.access_token}`, Accept: "application/json", "Content-Type": "application/json" },
      body: JSON.stringify({ query }) });
    const text = await res.text();
    let out: any; try { out = JSON.parse(text); } catch (_) { out = { raw: text.slice(0, 2000) }; }
    run.result = { http: res.status, intuit_tid: res.headers.get("intuit_tid"), body: out };
    if (out?.data?.projectManagementCreateProject?.id) {
      const pr = (await q1(c, `select * from Customer where Id = '${out.data.projectManagementCreateProject.id}'`)).Customer?.[0] ?? null;
      run.result = { ...(run.result as Record<string, unknown>), as_customer: pr ? { id: pr.Id, name: pr.FullyQualifiedName, job: pr.Job, isProject: pr.IsProject } : null };
    } else if (!res.ok || out?.errors) run.error = `Intuit said ${res.status}: ${JSON.stringify(out?.errors ?? out).slice(0, 800)}`;
  } catch (e) {
    run.error = String((e as Error).message ?? e);
  }
  await dbWrite("POST", "qbo_test_runs", run);
  return run;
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
    const body = await req.json().catch(() => ({}));
    // the minute sync (measurement-sync) may run the automatic step only
    const kpiKey = Deno.env.get("KPI_IMPORT_KEY") ?? "";
    const gidcKey = req.headers.get("x-gidc-key") ?? "";
    // security review 25 Dec 2026: compare the server key in constant time, like every other function
    const keyOk = (() => { if (!gidcKey || !kpiKey || gidcKey.length !== kpiKey.length) return false;
      let d = 0; for (let i = 0; i < kpiKey.length; i++) d |= gidcKey.charCodeAt(i) ^ kpiKey.charCodeAt(i); return d === 0; })();
    if (keyOk && body.action === "auto") return json({ ok: true, ...(await autoRun()) });
    // the server program that files invoice PDFs into the order folders (Andrew 24 Dec)
    if (keyOk && body.action === "pdf_sync") return json({ ok: true, ...(await pdfSync()) });
    if (keyOk && body.action === "pdf_filed") return json({ ok: true, ...(await pdfFiled(body.results)) });
    const userId = await adminId(req);
    if (!userId) return json({ error: "Administrators only." }, 403);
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
      // invoicing only. Andrew 20 Dec tested the Projects scope: Intuit said
      // "invalid scope" (the app's partner tier does not include Projects)
      u.searchParams.set("scope", "com.intuit.quickbooks.accounting");
      u.searchParams.set("redirect_uri", REDIRECT);
      u.searchParams.set("state", state);
      return json({ url: u.toString() });
    }
    if (body.action === "next_number") return json({ ok: true, ...(await nextNumber()) });
    if (body.action === "disconnect") return json({ ok: true, ...(await disconnect()) });
    if (body.action === "scan") return json({ ok: true, scan: await scan(userId) });
    if (body.action === "dealer_check") return json({ ok: true, ...(await dealerCheck(body.invoices)) });
    if (body.action === "dealer_send") return json({ ok: true, ...(await dealerSend(body.ids)) });
    if (body.action === "test_dealer") return json({ ok: true, run: await testDealer(userId, body.invoice_id) });
    if (body.action === "retail_send") return json({ ok: true, ...(await retailSend(userId, String(body.job_id ?? ""), body.invoice, body.force === true)) });
    if (body.action === "pdf_preview") return json({ ok: true, ...(await pdfPreview(userId)) });
    if (body.action === "retail_preview") return json({ ok: true, ...(await retailPreview(String(body.job_id ?? ""), body.invoice)) });
    if (body.action === "auto") return json({ ok: true, ...(await autoRun()) });
    if (body.action === "move_projects") return json({ ok: true, ...(await moveToProjects()) });
    if (body.action === "test_project") return json({ ok: true, run: await testProject(userId) });
    if (body.action === "overview") return json({ ok: true, ...(await overview()) });
    if (body.action === "set_auto") return json({ ok: true, ...(await setAuto(body.on, body.from)) });
    if (body.action === "pdf") return json({ ok: true, ...(await invoicePdf(String(body.kind ?? ""), String(body.id ?? ""))) });
    if (body.action === "test_dealer_records") return json({ ok: true, ...(await testDealerRecords(userId, body.invoices)) });
    if (body.action === "test_retail") return json({ ok: true, run: await testRetail(userId, body.job_id, body.invoice) });
    return json({ error: "Unknown action." }, 400);
  } catch (e) {
    console.log("error", String((e as Error).message ?? e));
    return json({ error: String((e as Error).message ?? e) }, 500);
  }
});
