// Supabase Edge Function: qbocallback   (Tools 3.52, 20 Dec 2026)
//
// Andrew, 20 Dec 2026: invoices go straight into QuickBooks Online. This is
// the connection to QuickBooks: the one time Connect QuickBooks sign in, the
// tokens that keep it connected, and a read only scan of the company so the
// invoice builder matches how customers, projects, products and tax codes are
// set up today. It never writes anything into QuickBooks.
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
    return json({ error: "Unknown action." }, 400);
  } catch (e) {
    console.log("error", String((e as Error).message ?? e));
    return json({ error: String((e as Error).message ?? e) }, 500);
  }
});
