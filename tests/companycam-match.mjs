// CompanyCam 2.89, Andrew 8 Dec: which existing CompanyCam project a job may link to.
// Condos share a street, so the street, the unit and the whole name must all match.
//   node --experimental-strip-types tests/companycam-match.mjs
// Runs the edge function against stand ins (never Supabase or CompanyCam).
let handler; const env = {SUPABASE_URL:'https://sb', SUPABASE_ANON_KEY:'anon', SUPABASE_SERVICE_ROLE_KEY:'svc', COMPANYCAM_TOKEN:'tok'};
globalThis.Deno = { serve: h => { handler = h; }, env: { get: k => env[k] } };
console.log = (() => { const o = console.log; return (...a) => { if (String(a[0]).startsWith('RESULT')) o(...a); }; })();
let job, cc, query;
globalThis.fetch = async (url, init={}) => {
  const J = (o, s=200) => new Response(JSON.stringify(o), {status:s});
  if (url.endsWith('/auth/v1/user')) return J({id:'u1', email:'n@g.ca'});
  if (url.includes('/rest/v1/profiles?')) return J([{name:'Nick', role:'sales'}]);
  if (url.includes('/rest/v1/jobs?')) return J([{id:'j1', customer: job.customer, data: job}]);
  if (url.includes('companycam_projects?select')) return J([]);
  if (url.includes('companycam_projects?on_conflict')) return J([], 201);
  if (url.startsWith('https://api.companycam.com/v2/projects?')) { query = decodeURIComponent(url.split('query=')[1]); return J(cc); }
  if (url === 'https://api.companycam.com/v2/projects') return J({id:'NEW'}, 201);
  return J({}, 404);
};
await import(process.argv[2] || new URL('../supabase/functions/companycam/index.ts', import.meta.url).href);
const t = async (name, j, projects, want) => {
  job = j; cc = projects;
  const r = await handler(new Request('https://f', {method:'POST', headers:{Authorization:'Bearer x'}, body:JSON.stringify({action:'project', job:'j1'})}));
  const b = await r.json(); const ok = b.project === want;
  console.log('RESULT', ok ? 'PASS' : 'FAIL', name, '->', b.project, '(searched "' + query + '")'); if (!ok) process.exitCode = 1;
};
const P = (id, name, a1, a2, city='Toronto') => ({id, name, address:{street_address_1:a1, street_address_2:a2 || '', city}});
const J = (customer, address, city='Toronto') => ({customer, address, city});
await t('house, same name and street', J('Mary Smith', '12 Main Street', 'Cambridge'), [P('A','Mary Smith','12 Main St','', 'Cambridge')], 'A');
await t('house, name written Smith, Mary', J('Mary Smith', '12 Main St', 'Cambridge'), [P('A','Smith, Mary','12 Main St','', 'Cambridge')], 'A');
await t('same street, different person', J('Mary Smith', '12 Main St', 'Cambridge'), [P('A','Bob Jones','12 Main St','', 'Cambridge')], 'NEW');
await t('same first name only is not enough', J('John Lee', '12 Main St', 'Cambridge'), [P('A','John Smith','12 Main St','', 'Cambridge')], 'NEW');
await t('condo, same unit and name (Unit 1203)', J('Ann Ko', 'Unit 1203, 55 Bay St'), [P('A','Ann Ko','55 Bay Street','Unit 1203')], 'A');
await t('condo, 1203-55 Bay St against Suite 1203', J('Ann Ko', '1203-55 Bay St'), [P('A','Ann Ko','55 Bay St','Suite 1203')], 'A');
await t('condo, #1203 against Apt 1203', J('Ann Ko', '55 Bay St #1203'), [P('A','Ann Ko','55 Bay St Apt 1203','')], 'A');
await t('condo, different unit same name', J('Ann Ko', 'Unit 1204, 55 Bay St'), [P('A','Ann Ko','55 Bay St','Unit 1203')], 'NEW');
await t('condo, same unit different name', J('Raj Patel', 'Unit 1203, 55 Bay St'), [P('A','Ann Ko','55 Bay St','Unit 1203')], 'NEW');
await t('condo unit on the job, none on the project', J('Ann Ko', 'Unit 1203, 55 Bay St'), [P('A','Ann Ko','55 Bay St','')], 'NEW');
await t('no unit on the job, unit on the project', J('Ann Ko', '55 Bay St'), [P('A','Ann Ko','55 Bay St','Unit 1203')], 'NEW');
await t('different city', J('Mary Smith', '12 Main St', 'Guelph'), [P('A','Mary Smith','12 Main St','', 'Cambridge')], 'NEW');
