// The institution's own file services (D253): iLovePDF shrinks PDFs, remove.bg clears photo
// backgrounds (used by the passport editor). Keys come from the database for each job and are never
// written to logs or errors.

export type Problem = 'key_refused' | 'no_credit' | 'error';

export class ServiceError extends Error {
  constructor(readonly problem: Problem, message: string) {
    super(message);
  }
}

/** A short, key-free description of a failure. */
export function shortError(e: unknown): string {
  const text = e instanceof Error ? e.message : String(e);
  return text.replace(/project_public_[A-Za-z0-9_]+/g, 'project_public_…').slice(0, 300);
}

function problemOf(status: number): Problem {
  if (status === 401 || status === 403) return 'key_refused';
  if (status === 402 || status === 429) return 'no_credit';
  return 'error';
}

async function failed(service: string, res: Response): Promise<ServiceError> {
  const text = (await res.text().catch(() => '')).slice(0, 200);
  return new ServiceError(
    problemOf(res.status),
    `${service} answered ${res.status} ${text}`.trim(),
  );
}

const ILOVEPDF = 'https://api.ilovepdf.com/v1';

async function ilovepdfToken(key: string, f: typeof fetch): Promise<string> {
  const res = await f(`${ILOVEPDF}/auth`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ public_key: key }),
  });
  if (!res.ok) throw await failed('iLovePDF', res);
  const body = await res.json() as { token?: string };
  if (!body.token) throw new ServiceError('error', 'iLovePDF gave no token');
  return body.token;
}

type Start = { server: string; task: string; remaining_files?: number; remaining_credits?: number };

async function ilovepdfStart(token: string, f: typeof fetch): Promise<Start> {
  const res = await f(`${ILOVEPDF}/start/compress`, {
    headers: { authorization: `Bearer ${token}` },
  });
  if (!res.ok) throw await failed('iLovePDF', res);
  const s = await res.json() as Start;
  if (!s.server || !s.task) throw new ServiceError('error', 'iLovePDF gave no task');
  return s;
}

const left = (s: Start) => s.remaining_credits ?? s.remaining_files ?? null;

/** The key works; returns what the account has left when iLovePDF says. */
export async function ilovepdfTest(key: string, f: typeof fetch): Promise<number | null> {
  const token = await ilovepdfToken(key, f);
  return left(await ilovepdfStart(token, f));
}

/** Upload, compress ("recommended"), download. */
export async function ilovepdfCompress(
  key: string,
  f: typeof fetch,
  pdf: Uint8Array,
  name: string,
): Promise<{ bytes: Uint8Array; credits: number | null }> {
  const token = await ilovepdfToken(key, f);
  const start = await ilovepdfStart(token, f);
  const base = `https://${start.server}/v1`;
  const auth = { authorization: `Bearer ${token}` };
  const form = new FormData();
  form.append('task', start.task);
  form.append('file', new Blob([pdf as BlobPart], { type: 'application/pdf' }), 'file.pdf');
  const up = await f(`${base}/upload`, { method: 'POST', headers: auth, body: form });
  if (!up.ok) throw await failed('iLovePDF', up);
  const { server_filename } = await up.json() as { server_filename?: string };
  if (!server_filename) throw new ServiceError('error', 'iLovePDF did not keep the file');
  const proc = await f(`${base}/process`, {
    method: 'POST',
    headers: { ...auth, 'content-type': 'application/json' },
    body: JSON.stringify({
      task: start.task,
      tool: 'compress',
      compression_level: 'recommended',
      files: [{ server_filename, filename: name.endsWith('.pdf') ? name : `${name}.pdf` }],
    }),
  });
  if (!proc.ok) throw await failed('iLovePDF', proc);
  const down = await f(`${base}/download/${start.task}`, { headers: auth });
  if (!down.ok) throw await failed('iLovePDF', down);
  const bytes = new Uint8Array(await down.arrayBuffer());
  if (bytes.length < 5) throw new ServiceError('error', 'iLovePDF sent an empty file');
  const after = left(start);
  return { bytes, credits: after === null ? null : Math.max(after - 1, 0) };
}

/** The key works; returns the credits left (paid credits and free calls). */
export async function removebgTest(key: string, f: typeof fetch): Promise<number | null> {
  const res = await f('https://api.remove.bg/v1.0/account', {
    headers: { 'X-Api-Key': key, accept: 'application/json' },
  });
  if (!res.ok) throw await failed('remove.bg', res);
  const body = await res.json() as {
    data?: { attributes?: { credits?: { total?: number }; api?: { free_calls?: number } } };
  };
  const a = body.data?.attributes;
  if (!a) return null;
  return Math.floor(a.credits?.total ?? 0) + (a.api?.free_calls ?? 0);
}
