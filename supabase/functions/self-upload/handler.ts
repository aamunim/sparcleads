// self-upload: a paper the applicant sends from the self-service page (§6.4.4 3, D316). The page's own
// server passes the file on with the link's token and the browser's session; self_upload_begin() checks
// both and the limits. What the file really is comes from its first bytes, never from its name.

export type Env = { SUPABASE_URL?: string; SUPABASE_SERVICE_ROLE_KEY?: string };
export type Deps = { env: Env; fetch: typeof fetch };

export const MAX_BYTES = 4 * 1024 * 1024;
const BUCKET = 'applicant-papers';

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json', 'cache-control': 'no-store' },
  });
const no = (error: string, status = 200) => json({ ok: false, error }, status);

/** The type by the first bytes: JPEG, PNG, WebP or PDF; anything else is null. */
export function sniff(b: Uint8Array): string | null {
  const at = (from: number, s: string) => [...s].every((c, i) => b[from + i] === c.charCodeAt(0));
  if (b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return 'image/jpeg';
  if (b[0] === 0x89 && at(1, 'PNG\r\n\x1a\n')) return 'image/png';
  if (at(0, 'RIFF') && at(8, 'WEBP')) return 'image/webp';
  if (at(0, '%PDF-')) return 'application/pdf';
  return null;
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method !== 'POST') return no('method', 405);
  const { SUPABASE_URL: url, SUPABASE_SERVICE_ROLE_KEY: key } = deps.env;
  if (!url || !key) return no('setup', 503);
  if (Number(req.headers.get('content-length') ?? 0) > MAX_BYTES + 20_000) return no('size', 413);

  let form: FormData;
  try {
    form = await req.formData();
  } catch {
    return no('invalid', 400);
  }
  const text = (k: string) => {
    const v = form.get(k);
    return typeof v === 'string' ? v : null;
  };
  const file = form.get('file');
  if (!(file instanceof File)) return no('invalid', 400);
  if (file.size > MAX_BYTES || file.size === 0) return no('size');
  const bytes = new Uint8Array(await file.arrayBuffer());
  const mime = sniff(bytes);
  if (!mime) return no('type');

  const service = { apikey: key, authorization: `Bearer ${key}` };
  const rpc = async (name: string, body: unknown) => {
    const res = await deps.fetch(`${url}/rest/v1/rpc/${name}`, {
      method: 'POST',
      headers: { ...service, 'content-type': 'application/json' },
      body: JSON.stringify(body),
    });
    if (!res.ok) throw new Error(`${name}: ${res.status}`);
    return res.status === 204 ? null : await res.json();
  };

  try {
    const begun = await rpc('self_upload_begin', {
      p_token: text('token'),
      p_session: text('session'),
      p_paper: text('paper'),
      p_name: file.name,
      p_mime: mime,
      p_size: bytes.length,
    });
    if (begun?.ok !== true) return no(String(begun?.error ?? 'invalid'));
    let stored = false;
    try {
      const put = await deps.fetch(`${url}/storage/v1/object/${BUCKET}/${begun.path}`, {
        method: 'POST',
        headers: { ...service, 'content-type': mime },
        body: bytes,
      });
      stored = put.ok;
      if (!put.ok) console.error('storage', put.status);
      await put.body?.cancel();
    } catch (e) {
      console.error('storage', e instanceof Error ? e.name : 'error');
    }
    const trash = await rpc('self_upload_done', { p_id: begun.id, p_ok: stored }) as
      | string[]
      | null;
    if (trash?.length) await sweep(deps, url, service, trash, rpc);
    return stored ? json({ ok: true }) : no('network');
  } catch (e) {
    console.error(e instanceof Error ? e.message : 'error');
    return no('network');
  }
}

/** Removes files whose record is gone. A failure only means the next upload tries again. */
async function sweep(
  deps: Deps,
  url: string,
  service: Record<string, string>,
  paths: string[],
  rpc: (name: string, body: unknown) => Promise<unknown>,
) {
  try {
    const res = await deps.fetch(`${url}/storage/v1/object/${BUCKET}`, {
      method: 'DELETE',
      headers: { ...service, 'content-type': 'application/json' },
      body: JSON.stringify({ prefixes: paths }),
    });
    await res.body?.cancel();
    if (res.ok) await rpc('self_upload_trashed', { p_paths: paths });
  } catch {
    // next time
  }
}
