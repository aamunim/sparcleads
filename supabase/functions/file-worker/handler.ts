// file-worker: woken by private.file_kick() (pg_net, cron `file-tick` and right after an action). It
// answers at once and works in the background: key tests, then PDFs over their limit. Each PDF is read
// from the private `lead-files` bucket, shrunk by the institution's iLovePDF account, written back as a
// new object in the same lead folder, and reported; the original object stays.

import {
  ilovepdfCompress,
  ilovepdfTest,
  removebgTest,
  ServiceError,
  shortError,
} from './services.ts';

export type Env = {
  SUPABASE_URL?: string;
  SUPABASE_SERVICE_ROLE_KEY?: string;
  PUSH_SEND_SECRET?: string;
};

export type Deps = {
  env: Env;
  fetch: typeof fetch;
  now: () => number;
  uuid: () => string;
  defer: (work: Promise<unknown>) => void;
};

function headers(deps: Deps, extra: Record<string, string> = {}): Record<string, string> {
  return {
    apikey: deps.env.SUPABASE_SERVICE_ROLE_KEY!,
    authorization: `Bearer ${deps.env.SUPABASE_SERVICE_ROLE_KEY}`,
    ...extra,
  };
}

export async function rpc(deps: Deps, name: string, body: unknown): Promise<unknown> {
  const res = await deps.fetch(`${deps.env.SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: headers(deps, { 'content-type': 'application/json' }),
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new Error(`${name} failed: ${res.status}`);
  const text = await res.text();
  return text ? JSON.parse(text) : null;
}

const objectUrl = (deps: Deps, path: string) =>
  `${deps.env.SUPABASE_URL}/storage/v1/object/lead-files/${
    path.split('/').map(encodeURIComponent).join('/')
  }`;

async function readObject(deps: Deps, path: string): Promise<Uint8Array> {
  const res = await deps.fetch(objectUrl(deps, path), { headers: headers(deps) });
  if (!res.ok) throw new Error(`could not read the stored PDF (${res.status})`);
  return new Uint8Array(await res.arrayBuffer());
}

async function writeObject(deps: Deps, path: string, bytes: Uint8Array): Promise<void> {
  const res = await deps.fetch(objectUrl(deps, path), {
    method: 'POST',
    headers: headers(deps, { 'content-type': 'application/pdf' }),
    body: bytes as BodyInit,
  });
  if (!res.ok) throw new Error(`could not store the smaller PDF (${res.status})`);
}

type Service = 'ilovepdf' | 'removebg';
type TestJob = { institution_id: string; service: Service; key: string };
type PdfJob = {
  id: string;
  institution_id: string;
  name: string;
  path: string;
  size: number;
  limit_kb: number;
  key: string;
};
type Claim = { tests: TestJob[]; pdfs: PdfJob[] };

async function runTest(deps: Deps, j: TestJob): Promise<void> {
  let ok = false;
  let problem: string | null = null;
  let error: string | null = null;
  let credits: number | null = null;
  try {
    credits = j.service === 'ilovepdf'
      ? await ilovepdfTest(j.key, deps.fetch)
      : await removebgTest(j.key, deps.fetch);
    ok = true;
  } catch (e) {
    problem = e instanceof ServiceError ? e.problem : 'error';
    error = shortError(e);
  }
  await rpc(deps, 'file_worker_test_done', {
    p_institution_id: j.institution_id,
    p_service: j.service,
    p_ok: ok,
    p_problem: problem,
    p_error: error,
    p_credits: credits,
  });
}

async function runPdf(deps: Deps, j: PdfJob): Promise<void> {
  try {
    const original = await readObject(deps, j.path);
    const { bytes, credits } = await ilovepdfCompress(j.key, deps.fetch, original, j.name);
    if (bytes.length >= original.length) {
      // Nothing gained: keep the original.
      await rpc(deps, 'file_worker_pdf_done', {
        p_id: j.id,
        p_ok: true,
        p_path: j.path,
        p_size: original.length,
        p_credits: credits,
      });
      return;
    }
    const folder = j.path.slice(0, j.path.lastIndexOf('/'));
    const path = `${folder}/${deps.uuid()}.pdf`;
    await writeObject(deps, path, bytes);
    await rpc(deps, 'file_worker_pdf_done', {
      p_id: j.id,
      p_ok: true,
      p_path: path,
      p_size: bytes.length,
      p_credits: credits,
    });
  } catch (e) {
    const error = shortError(e);
    if (e instanceof ServiceError && e.problem !== 'error') {
      await rpc(deps, 'file_worker_problem', {
        p_institution_id: j.institution_id,
        p_service: 'ilovepdf',
        p_problem: e.problem,
        p_error: error,
      });
    }
    await rpc(deps, 'file_worker_pdf_done', { p_id: j.id, p_ok: false, p_error: error });
  }
}

const RUN_MS = 50_000;

export async function work(deps: Deps): Promise<number> {
  const start = deps.now();
  let total = 0;
  while (deps.now() - start < RUN_MS) {
    let claim: Claim;
    try {
      claim = (await rpc(deps, 'file_worker_claim', { p_limit: 3 })) as Claim;
    } catch (e) {
      console.error('file-worker claim failed', shortError(e));
      break;
    }
    const jobs = [
      ...claim.tests.map((t) => runTest(deps, t)),
      ...claim.pdfs.map((p) => runPdf(deps, p)),
    ];
    if (jobs.length === 0) break;
    const results = await Promise.allSettled(jobs);
    for (const r of results) {
      if (r.status === 'rejected') console.error('file-worker job failed', shortError(r.reason));
    }
    total += jobs.length;
  }
  return total;
}

function sameSecret(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

export function handle(req: Request, deps: Deps): Response {
  if (req.method !== 'POST') return new Response(null, { status: 405 });
  const secret = deps.env.PUSH_SEND_SECRET ?? '';
  if (!secret || !sameSecret(req.headers.get('x-file-secret') ?? '', secret)) {
    return new Response('unauthorized', { status: 401 });
  }
  if (!deps.env.SUPABASE_URL || !deps.env.SUPABASE_SERVICE_ROLE_KEY) {
    return new Response('not configured', { status: 500 });
  }
  deps.defer(work(deps));
  return new Response('working', { status: 202 });
}
