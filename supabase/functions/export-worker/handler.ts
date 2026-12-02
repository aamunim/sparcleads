// export-worker: woken by private.export_tick() when an export waits. Claims it, reads every tenant
// table of that institution in pages (always filtered by institution, server side), writes one CSV
// per table and a manifest to exports/<institution_id>/<job_id>/, and reports the result (D40).

import { sha256Hex, toCsv } from './csv.ts';

export type Env = {
  SUPABASE_URL?: string;
  SUPABASE_SERVICE_ROLE_KEY?: string;
  PUSH_SEND_SECRET?: string;
};
export type Deps = { env: Env; fetch: typeof fetch };

type Job = { id: string; institution_id: string; format: string; slug: string };
type Part = { path: string; table: string; rows: number; bytes: number; sha256: string };

const PAGE = 5000;

function headers(env: Env, extra: Record<string, string> = {}) {
  return {
    apikey: env.SUPABASE_SERVICE_ROLE_KEY!,
    authorization: `Bearer ${env.SUPABASE_SERVICE_ROLE_KEY}`,
    ...extra,
  };
}

async function rpc(deps: Deps, name: string, body: unknown): Promise<unknown> {
  const res = await deps.fetch(`${deps.env.SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: headers(deps.env, { 'content-type': 'application/json' }),
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new Error(`${name} failed: ${res.status}`);
  return await res.json();
}

async function upload(deps: Deps, path: string, text: string, type: string) {
  const res = await deps.fetch(`${deps.env.SUPABASE_URL}/storage/v1/object/exports/${path}`, {
    method: 'POST',
    headers: headers(deps.env, { 'content-type': type, 'x-upsert': 'true' }),
    body: text,
  });
  if (!res.ok) throw new Error(`upload ${path} failed: ${res.status}`);
}

async function removeAll(deps: Deps, paths: string[]) {
  if (paths.length === 0) return;
  await deps.fetch(`${deps.env.SUPABASE_URL}/storage/v1/object/exports`, {
    method: 'DELETE',
    headers: headers(deps.env, { 'content-type': 'application/json' }),
    body: JSON.stringify({ prefixes: paths }),
  });
}

/** Reads one table page by page; the key of the last row is the next page's start. */
async function readTable(deps: Deps, jobId: string, table: string) {
  const rows: Record<string, unknown>[] = [];
  let after: string | null = null;
  for (;;) {
    const page = (await rpc(deps, 'export_page', {
      p_job_id: jobId,
      p_table: table,
      p_after: after,
      p_limit: PAGE,
    })) as Record<string, unknown>[];
    rows.push(...page);
    if (page.length < PAGE) break;
    const last = { ...page[page.length - 1] };
    delete last.institution_id;
    after = JSON.stringify(last);
  }
  return rows;
}

export async function runJob(deps: Deps, job: Job): Promise<string> {
  const tables = (await rpc(deps, 'export_tables', {})) as string[];
  const base = `${job.institution_id}/${job.id}`;
  const parts: Part[] = [];
  const counts: Record<string, number> = {};
  try {
    for (const [i, table] of tables.entries()) {
      const rows = await readTable(deps, job.id, table);
      if (rows.some((r) => r.institution_id !== job.institution_id)) {
        throw new Error(`row of another institution in ${table}`); // never expected; checked anyway
      }
      const csv = '﻿' + toCsv(rows);
      const path = `${base}/${table}.csv`;
      await upload(deps, path, csv, 'text/csv; charset=utf-8');
      parts.push({
        path,
        table,
        rows: rows.length,
        bytes: new TextEncoder().encode(csv).length,
        sha256: await sha256Hex(csv),
      });
      counts[table] = rows.length;
      const status = await rpc(deps, 'export_report', {
        p_job_id: job.id,
        p_status: 'running',
        p_progress: Math.floor(((i + 1) / tables.length) * 95),
        p_parts: parts,
        p_row_counts: counts,
      });
      if (status !== 'running') {
        await removeAll(deps, parts.map((p) => p.path)); // cancelled: partial files go
        return String(status);
      }
    }
    const manifest = JSON.stringify(
      {
        institution_id: job.institution_id,
        slug: job.slug,
        job_id: job.id,
        created_at: new Date().toISOString(),
        files: parts,
      },
      null,
      2,
    );
    await upload(deps, `${base}/manifest.json`, manifest, 'application/json');
    return String(
      await rpc(deps, 'export_report', {
        p_job_id: job.id,
        p_status: 'ready',
        p_progress: 100,
        p_parts: [...parts, {
          path: `${base}/manifest.json`,
          table: 'manifest',
          rows: 0,
          bytes: manifest.length,
          sha256: await sha256Hex(manifest),
        }],
        p_row_counts: counts,
      }),
    );
  } catch (e) {
    await rpc(deps, 'export_report', {
      p_job_id: job.id,
      p_status: 'failed',
      p_progress: null,
      p_parts: parts,
      p_row_counts: counts,
      p_error: String(e).slice(0, 500),
    });
    return 'failed';
  }
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method !== 'POST') return new Response(null, { status: 405 });
  const secret = deps.env.PUSH_SEND_SECRET ?? '';
  if (!secret || req.headers.get('x-push-secret') !== secret) {
    return new Response('unauthorized', { status: 401 });
  }
  if (!deps.env.SUPABASE_URL || !deps.env.SUPABASE_SERVICE_ROLE_KEY) {
    return new Response('not configured', { status: 500 });
  }
  const job = (await rpc(deps, 'export_claim', {})) as Job | null;
  if (!job) return Response.json({ job: null });
  return Response.json({ job: job.id, status: await runJob(deps, job) });
}
