// job-files: the server's side of saving job PDFs into the customer folders
// on SVR-GDDC (Andrew 25 Dec 2026). See sql/job-files.sql for the whole flow.
//
// Only the server calls it, with x-gidc-key = KPI_IMPORT_KEY (the same key the
// other server programs use). Verify JWT can stay ON: the server sends the
// publishable key as its bearer.
//
//   pending  {limit}           PDFs waiting to be filed, each with a one hour
//                              download link, the job's customer and Access link,
//                              and the copies already filed that it replaces
//   done     {id, filed_path, archived: [{id, path}]}
//   failed   {id, error}
//
// Secrets: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY (always there), KPI_IMPORT_KEY.

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-gidc-key",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, status = 200) =>
  new Response(JSON.stringify(b), { status, headers: { ...CORS, "Content-Type": "application/json" } });

function sameSecret(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

type Row = {
  hold?: boolean;
  id: string; job_id: string; key: string; kind: string; grp: string; folder: string; title: string;
  bucket: string; path: string; made_at: string; doc_at: string | null; filed_path: string | null;
  archived_at: string | null; meta: Record<string, unknown>; tries: number;
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const url = Deno.env.get("SUPABASE_URL") ?? "";
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const secret = Deno.env.get("KPI_IMPORT_KEY") ?? "";
  if (!url || !service) return json({ error: "This function cannot see its own environment." }, 500);
  const given = req.headers.get("x-gidc-key") ?? "";
  if (!secret || !given || !sameSecret(given, secret)) return json({ error: "Not allowed" }, 401);

  const svc = { apikey: service, Authorization: `Bearer ${service}` };
  const rest = (path: string, init: RequestInit = {}) =>
    fetch(`${url}/rest/v1/${path}`, { ...init, headers: { ...svc, "Content-Type": "application/json", ...(init.headers ?? {}) } });
  const read = async <T>(path: string): Promise<T[]> => {
    const r = await rest(path);
    if (!r.ok) throw new Error(`${path.split("?")[0]}: ${r.status} ${(await r.text()).slice(0, 200)}`);
    return await r.json();
  };
  const patchRow = async (id: string, body: Record<string, unknown>) => {
    const r = await rest(`job_files?id=eq.${encodeURIComponent(id)}`, {
      method: "PATCH", headers: { Prefer: "return=representation" }, body: JSON.stringify(body) });
    if (!r.ok) throw new Error(`Could not update ${id}: ${r.status} ${await r.text()}`);
    const rows = await r.json();
    if (!rows.length) throw new Error(`No job file ${id}`);   // PostgREST answers 200 [] when nothing matched
    return rows[0];
  };

  let body: Record<string, unknown> = {};
  try { body = await req.json(); } catch { /* empty */ }
  const action = String(body.action ?? "");

  try {
    if (action === "pending") {
      const limit = Math.min(Math.max(Number(body.limit) || 20, 1), 100);
      // a file that failed waits longer each time (a minute per try, at most an hour): "not sold yet" can take weeks
      const rows = (await read<Row & { error_at: string | null }>(`job_files?filed_at=is.null&hold=is.false&order=tries.asc,doc_at.asc.nullsfirst,made_at.asc&limit=500` +
        `&select=id,job_id,key,kind,grp,folder,title,bucket,path,made_at,doc_at,filed_path,archived_at,meta,tries,error_at`))
        .filter((r) => !r.error_at || Date.now() - Date.parse(r.error_at) >= Math.min(r.tries || 1, 60) * 60000)
        .slice(0, limit);
      if (!rows.length) return json({ ok: true, files: [] });
      const jobIds = [...new Set(rows.map((r) => r.job_id))];
      const inList = jobIds.map((j) => `"${j.replace(/"/g, "")}"`).join(",");
      const jobs = await read<{ id: string; access_estimate_id: number | null; customer?: string }>(
        `jobs?id=in.(${encodeURIComponent(inList)})&select=id,access_estimate_id,` +
        `customer:data->>customer,address:data->>address,city:data->>city,date:data->>date,quoteNo:data->>quoteNo,created:data->>created`);
      const est = [...new Set(jobs.map((j) => j.access_estimate_id).filter((x) => x != null))];
      const acc = est.length ? await read<Record<string, unknown>>(
        `access_customers?estimate_id=in.(${est.join(",")})&select=estimate_id,order_id,order_no,first_name,last_name,address,city,created_on,sold_on`) : [];
      // every row of these jobs, for the copies each new file replaces and the closet revision number
      const all = await read<Row>(`job_files?job_id=in.(${encodeURIComponent(inList)})` +
        `&select=id,job_id,key,kind,grp,folder,title,made_at,doc_at,filed_path,archived_at,hold`);
      const files = [];
      for (const r of rows) {
        const j = jobs.find((x) => x.id === r.job_id) as unknown as Record<string, unknown> | undefined;
        const a = j && j.access_estimate_id != null ? acc.find((x) => x.estimate_id === j.access_estimate_id) ?? null : null;
        const sameGrp = all.filter((x) => x.job_id === r.job_id && x.grp === r.grp);
        // one at a time, oldest first, so each newer copy sees the older one filed and moves it to Archive
        const when = (x: Row) => String(x.doc_at ?? x.made_at);
        if (sameGrp.some((x) => x.id !== r.id && !x.hold && !x.filed_path && when(x) < when(r))) continue;
        const replaces = sameGrp.filter((x) => x.id !== r.id && x.filed_path && !x.archived_at)
          .map((x) => ({ id: x.id, path: x.filed_path, title: x.title }));
        let title = r.title;
        if (r.kind === "closet") {
          const order = sameGrp.slice().sort((p, q) => String(p.doc_at ?? p.made_at).localeCompare(String(q.doc_at ?? q.made_at)));
          title = `Closet Design Rev ${order.findIndex((x) => x.id === r.id) + 1}`;
        }
        const s = await fetch(`${url}/storage/v1/object/sign/${r.bucket}/${encodeURI(r.path)}`,
          { method: "POST", headers: { ...svc, "Content-Type": "application/json" }, body: JSON.stringify({ expiresIn: 3600 }) });
        const link = s.ok ? `${url}/storage/v1${(await s.json()).signedURL}` : "";
        files.push({
          id: r.id, job_id: r.job_id, key: r.key, kind: r.kind, grp: r.grp, folder: r.folder, title,
          doc_at: r.doc_at ?? r.made_at, tries: r.tries, url: link,
          link_error: link ? "" : `The PDF is not in the store (${s.status})`,
          job: j ? { customer: j.customer ?? "", address: j.address ?? "", city: j.city ?? "", date: j.date ?? "",
                     quote_no: j.quoteNo ?? "", estimate_id: j.access_estimate_id } : null,
          access: a, replaces,
        });
      }
      return json({ ok: true, files });
    }

    if (action === "done") {
      const id = String(body.id ?? ""), fp = String(body.filed_path ?? "");
      if (!id || !fp) return json({ error: "Send id and filed_path" }, 400);
      const now = new Date().toISOString();
      for (const a of (Array.isArray(body.archived) ? body.archived : []) as { id?: string; path?: string }[]) {
        if (a?.id && a?.path) await patchRow(String(a.id), { archived_at: now, archived_path: String(a.path) });
      }
      const row = await patchRow(id, { filed_at: now, filed_path: fp, last_error: null });
      return json({ ok: true, id: row.id });
    }

    if (action === "failed") {
      const id = String(body.id ?? "");
      if (!id) return json({ error: "Send id" }, 400);
      const cur = await read<{ tries: number }>(`job_files?id=eq.${encodeURIComponent(id)}&select=tries`);
      if (!cur.length) return json({ error: "No such job file" }, 404);
      await patchRow(id, { tries: (cur[0].tries ?? 0) + 1, last_error: String(body.error ?? "").slice(0, 500),
                           error_at: new Date().toISOString() });
      return json({ ok: true });
    }

    /* ---- the job PDF robot on SVR-GDDC (Andrew 25 Dec: fully automated, no buttons) ---- */
    const rpcCall = async <T>(fn: string, args: Record<string, unknown> = {}): Promise<T> => {
      const r = await rest(`rpc/${fn}`, { method: "POST", body: JSON.stringify(args) });
      if (!r.ok) throw new Error(`${fn}: ${r.status} ${(await r.text()).slice(0, 200)}`);
      return await r.json();
    };
    if (action === "robot-jobs") {
      return json({ ok: true, jobs: await rpcCall<{ id: string; h: string }[]>("gidc_jf_robot_jobs") });
    }
    if (action === "robot-job") {
      const id = String(body.id ?? "");
      if (!id) return json({ error: "Send id" }, 400);
      const rows = await read<{ id: string; data: Record<string, unknown> }>(`jobs?id=eq.${encodeURIComponent(id)}&select=id,data`);
      if (!rows.length) return json({ error: "No such job" }, 404);
      const keys = (await read<{ key: string }>(`job_files?job_id=eq.${encodeURIComponent(id)}&select=key`)).map((x) => x.key);
      const cf = (rows[0].data?.closetFile ?? null) as { path?: string } | null;
      let design_url = "";
      if (cf?.path) {
        const s = await fetch(`${url}/storage/v1/object/sign/signed-contracts/${encodeURI(cf.path)}`,
          { method: "POST", headers: { ...svc, "Content-Type": "application/json" }, body: JSON.stringify({ expiresIn: 3600 }) });
        if (s.ok) design_url = `${url}/storage/v1${(await s.json()).signedURL}`;
      }
      return json({ ok: true, job: rows[0].data, keys, design_url });
    }
    if (action === "robot-finals") {
      return json({ ok: true, orders: await rpcCall<unknown[]>("gidc_jf_robot_finals") });
    }
    if (action === "robot-add") {
      const job = String(body.job ?? ""), key = String(body.key ?? ""), pdf = String(body.pdf ?? "");
      const kinds = ["initial", "estimate", "closet", "final"];
      if (!job || !key || !pdf || !kinds.includes(String(body.kind))) return json({ error: "Send job, key, kind, pdf" }, 400);
      const bytes = Uint8Array.from(atob(pdf), (c) => c.charCodeAt(0));
      if (new TextDecoder().decode(bytes.slice(0, 4)) !== "%PDF") return json({ error: "That is not a PDF" }, 400);
      const have = await read<{ id: string }>(`job_files?job_id=eq.${encodeURIComponent(job)}&key=eq.${encodeURIComponent(key)}&select=id`);
      if (have.length) return json({ ok: true, new: false });
      const path = `${job}/${key.replace(/[^\w.-]+/g, "-").slice(0, 80)}-${crypto.randomUUID().slice(0, 8)}.pdf`;
      const up = await fetch(`${url}/storage/v1/object/job-files/${encodeURI(path)}`,
        { method: "POST", headers: { ...svc, "Content-Type": "application/pdf" }, body: bytes });
      if (!up.ok) return json({ error: `The PDF could not be stored (${up.status})` }, 500);
      const ins = await rest("job_files?on_conflict=job_id,key", {
        method: "POST", headers: { Prefer: "resolution=ignore-duplicates,return=minimal" },
        body: JSON.stringify({ job_id: job, key, kind: body.kind, grp: String(body.grp ?? body.kind), folder: body.folder === "order" ? "order" : "quote",
          title: String(body.title ?? ""), bucket: "job-files", path, doc_at: body.doc_at ?? null, made_by_name: "Job PDF Robot",
          hold: false, meta: { ...(typeof body.meta === "object" && body.meta ? body.meta as Record<string, unknown> : {}), robot: true } }) });
      if (!ins.ok) return json({ error: `The record could not be saved (${ins.status} ${(await ins.text()).slice(0, 200)})` }, 500);
      return json({ ok: true, new: true });
    }

    return json({ error: "Unknown action" }, 400);
  } catch (e) {
    return json({ error: (e as Error).message }, 500);
  }
});
