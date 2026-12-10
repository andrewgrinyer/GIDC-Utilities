// CompanyCam 2.96/2.97, Andrew 9 Dec: a photo's GPS position reaches CompanyCam,
// both as photo.coordinates and written into the JPEG itself (EXIF GPS).
//   node --experimental-strip-types tests/companycam-photo-gps.mjs
// Runs the edge function against stand ins (never Supabase or CompanyCam).
import { readFileSync } from 'node:fs';
let handler; const env = {SUPABASE_URL:'https://sb', SUPABASE_ANON_KEY:'anon', SUPABASE_SERVICE_ROLE_KEY:'svc', COMPANYCAM_TOKEN:'tok'};
globalThis.Deno = { serve: h => { handler = h; }, env: { get: k => env[k] } };
const say = console.log; console.log = () => {};
let stored = null, posted = null, refuseCoords = false;
globalThis.fetch = async (url, init={}) => {
  const J = (o, s=200) => new Response(JSON.stringify(o), {status:s});
  if (url.endsWith('/auth/v1/user')) return J({id:'u1', email:'n@g.ca'});
  if (url.includes('/rest/v1/profiles?')) return J([{name:'Nick', role:'sales'}]);
  if (url.includes('/rest/v1/jobs?')) return J([{id:'j1', customer:'Mary Smith', data:{customer:'Mary Smith', address:'12 Main St', city:'Cambridge'}}]);
  if (url.includes('companycam_projects?select')) return J([{project_id:'P1', project_url:'https://app.companycam.com/projects/P1'}]);
  if (url.startsWith('https://sb/storage/v1/object/sign/')) return J({signedURL:'/object/sign/x.jpg?token=1'});
  if (url.startsWith('https://sb/storage/v1/object/list/')) return J([]);
  if (url.startsWith('https://sb/storage/v1/object/')) { stored = new Uint8Array(init.body); return J({Key:'x'}); }
  if (url === 'https://api.companycam.com/v2/projects/P1/photos') {
    const b = JSON.parse(init.body); if (refuseCoords && b.photo.coordinates) return J({errors:['coordinates']}, 422);
    posted = b; return J({id:'ph1', coordinates: b.photo.coordinates ?? null}, 201);
  }
  return J({}, 404);
};
await import(new URL('../supabase/functions/companycam/index.ts', import.meta.url).href);
let fails = 0; const check = (n, ok, got) => { say((ok ? 'PASS ' : 'FAIL ') + n + (ok ? '' : '  got: ' + JSON.stringify(got))); if (!ok) fails++; };
const img = readFileSync(new URL('../measurement-app/1-lite-clear.jpg', import.meta.url)).toString('base64');
const send = async (extra) => { stored = posted = null;
  const r = await handler(new Request('https://f', {method:'POST', headers:{Authorization:'Bearer x'},
    body:JSON.stringify(Object.assign({action:'photo', job:'j1', kind:'door', label:'Opening 1 Foyer 1', image:img, taken:Date.now()}, extra))}));
  return r.json(); };
const exifGps = b => { // find APP1 Exif and read the GPS rationals
  if (!b || b[2] !== 0xff || b[3] !== 0xe1) return null;
  const v = new DataView(b.buffer, b.byteOffset), T = 12;
  const r = o => [0, 1, 2].map(i => v.getUint32(T + o + i * 8, true) / v.getUint32(T + o + i * 8 + 4, true));
  const d = a => a[0] + a[1] / 60 + a[2] / 3600;
  return {lat: d(r(92)) * (b[T + 28 + 12 + 8] === 0x53 ? -1 : 1), lon: d(r(116)) * (b[T + 28 + 36 + 8] === 0x57 ? -1 : 1)};
};
let b = await send({lat:43.360123, lon:-80.312345});
check('CompanyCam gets photo.coordinates {lat, lon}', posted && posted.photo.coordinates && posted.photo.coordinates.lat === 43.360123 && posted.photo.coordinates.lon === -80.312345, posted && posted.photo);
const g = exifGps(stored);
check('the stored JPEG carries the GPS position in its EXIF', g && Math.abs(g.lat - 43.360123) < 1e-5 && Math.abs(g.lon + 80.312345) < 1e-5, g);
check('the answer says it went with a position', b.ok && b.located === true && b.ccCoords && b.ccCoords.lat === 43.360123, b);
b = await send({});
check('no position: no coordinates, file untouched', b.ok && posted && !posted.photo.coordinates && stored[2] === 0xff && stored[3] !== 0xe1, {b, head:[...stored.slice(0, 4)]});
refuseCoords = true; b = await send({lat:43.36, lon:-80.31});
check('CompanyCam refusing coordinates still takes the photo', b.ok && posted && !posted.photo.coordinates, b);
say(fails ? fails + ' FAILED' : 'ALL PASS'); process.exitCode = fails ? 1 : 0;
