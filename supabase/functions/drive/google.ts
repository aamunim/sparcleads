// The few calls of Google Drive v3 that are needed. With the scope drive.file Google shows only what this app made itself.

export type Keys = { GOOGLE_OAUTH_CLIENT_ID?: string; GOOGLE_OAUTH_CLIENT_SECRET?: string };

export const SCOPE = 'https://www.googleapis.com/auth/drive.file';
export const FOLDER = 'application/vnd.google-apps.folder';
const TOKEN = 'https://oauth2.googleapis.com/token';
const REVOKE = 'https://oauth2.googleapis.com/revoke';
const API = 'https://www.googleapis.com/drive/v3';
const WAIT = 20_000;

/** auth: the permission is gone, so it has to be connected again. full: no space left. gone: the file is not there. */
export type Problem = 'auth' | 'full' | 'gone' | null;

export class GoogleError extends Error {
  constructor(message: string, readonly problem: Problem = null) {
    super(message);
  }
}

type Body = Record<string, unknown>;

export async function ask(
  fetcher: typeof fetch,
  url: string,
  init: RequestInit,
): Promise<Response> {
  let res: Response;
  try {
    res = await fetcher(url, { signal: AbortSignal.timeout(WAIT), ...init });
  } catch {
    // the error text of fetch can hold the address
    throw new GoogleError('Google could not be reached.');
  }
  if (res.ok) return res;
  const body = await res.json().catch(() => null) as Body | null;
  const err = body?.error as
    | { message?: string; errors?: { reason?: string }[] }
    | string
    | undefined;
  if (typeof err === 'string') {
    // the token address answers {"error": "invalid_grant"}
    throw new GoogleError(`Google: ${err.slice(0, 100)}`, err === 'invalid_grant' ? 'auth' : null);
  }
  const reason = err?.errors?.[0]?.reason ?? '';
  const problem: Problem = res.status === 401
    ? 'auth'
    : reason === 'storageQuotaExceeded'
    ? 'full'
    : res.status === 404
    ? 'gone'
    : null;
  throw new GoogleError(`Google: ${(err?.message ?? String(res.status)).slice(0, 200)}`, problem);
}

const form = (body: Record<string, string>): RequestInit => ({
  method: 'POST',
  headers: { 'content-type': 'application/x-www-form-urlencoded' },
  body: new URLSearchParams(body),
});

const keys = (k: Keys) => ({
  client_id: k.GOOGLE_OAUTH_CLIENT_ID ?? '',
  client_secret: k.GOOGLE_OAUTH_CLIENT_SECRET ?? '',
});

export function consentUrl(k: Keys, redirect: string, state: string): string {
  return `https://accounts.google.com/o/oauth2/v2/auth?${new URLSearchParams({
    client_id: k.GOOGLE_OAUTH_CLIENT_ID ?? '',
    redirect_uri: redirect,
    response_type: 'code',
    scope: SCOPE,
    // a refresh token, also when this account said yes before
    access_type: 'offline',
    prompt: 'consent select_account',
    state,
  })}`;
}

export async function fromCode(
  fetcher: typeof fetch,
  k: Keys,
  code: string,
  redirect: string,
): Promise<{ access: string; refresh: string; scopes: string[] }> {
  const res = await ask(
    fetcher,
    TOKEN,
    form({ ...keys(k), code, redirect_uri: redirect, grant_type: 'authorization_code' }),
  );
  const b = await res.json() as Body;
  return {
    access: String(b.access_token ?? ''),
    refresh: String(b.refresh_token ?? ''),
    scopes: String(b.scope ?? '').split(' '),
  };
}

export async function fromRefresh(fetcher: typeof fetch, k: Keys, token: string): Promise<string> {
  const res = await ask(
    fetcher,
    TOKEN,
    form({ ...keys(k), refresh_token: token, grant_type: 'refresh_token' }),
  );
  return String((await res.json() as Body).access_token ?? '');
}

export async function revoke(fetcher: typeof fetch, token: string): Promise<void> {
  await (await ask(fetcher, REVOKE, form({ token }))).body?.cancel();
}

const bearer = (access: string) => ({ authorization: `Bearer ${access}` });

export type About = { account: string; email: string; full: boolean };

export async function about(fetcher: typeof fetch, access: string): Promise<About> {
  const fields = 'user(emailAddress,permissionId),storageQuota(limit,usage)';
  const res = await ask(fetcher, `${API}/about?fields=${encodeURIComponent(fields)}`, {
    headers: bearer(access),
  });
  const b = await res.json() as {
    user?: { emailAddress?: string; permissionId?: string };
    storageQuota?: { limit?: string; usage?: string };
  };
  const limit = Number(b.storageQuota?.limit ?? 0);
  return {
    account: b.user?.permissionId ?? '',
    email: b.user?.emailAddress ?? '',
    // an account without a limit sends none
    full: limit > 0 && Number(b.storageQuota?.usage ?? 0) >= limit,
  };
}

/** False when the folder was deleted, is in the bin, or belongs to another account. */
export async function folderThere(
  fetcher: typeof fetch,
  access: string,
  id: string,
): Promise<boolean> {
  try {
    const res = await ask(fetcher, `${API}/files/${encodeURIComponent(id)}?fields=trashed`, {
      headers: bearer(access),
    });
    return (await res.json() as Body).trashed !== true;
  } catch (e) {
    if (e instanceof GoogleError && e.problem === 'gone') return false;
    throw e;
  }
}

export async function makeFolder(
  fetcher: typeof fetch,
  access: string,
  name: string,
  parent?: string,
): Promise<string> {
  const res = await ask(fetcher, `${API}/files?fields=id`, {
    method: 'POST',
    headers: { ...bearer(access), 'content-type': 'application/json' },
    body: JSON.stringify({ name, mimeType: FOLDER, ...(parent ? { parents: [parent] } : {}) }),
  });
  const id = String((await res.json() as Body).id ?? '');
  if (!id) throw new GoogleError('Google made no folder.');
  return id;
}

/** The file that an earlier try already brought there, by the number we gave it. */
export async function findOurs(
  fetcher: typeof fetch,
  access: string,
  key: string,
): Promise<string | null> {
  const q = `appProperties has { key='lead_file' and value='${key}' } and trashed = false`;
  const res = await ask(
    fetcher,
    `${API}/files?${new URLSearchParams({ q, fields: 'files(id)' })}`,
    {
      headers: bearer(access),
    },
  );
  const b = await res.json() as { files?: { id: string }[] };
  return b.files?.[0]?.id ?? null;
}

/** A resumable upload in one go: the body is passed on as it comes and is never whole in memory. */
export async function upload(
  fetcher: typeof fetch,
  access: string,
  f: { key: string; name: string; mime: string; size: number; parent: string },
  body: ReadableStream<Uint8Array>,
): Promise<string> {
  const start = await ask(
    fetcher,
    'https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable&fields=id',
    {
      method: 'POST',
      headers: {
        ...bearer(access),
        'content-type': 'application/json; charset=UTF-8',
        'x-upload-content-type': f.mime,
        'x-upload-content-length': String(f.size),
      },
      body: JSON.stringify({
        name: f.name,
        parents: [f.parent],
        appProperties: { lead_file: f.key },
      }),
    },
  );
  await start.body?.cancel();
  const to = start.headers.get('location');
  if (!to) throw new GoogleError('Google gave no address for the upload.');
  const res = await ask(fetcher, to, {
    method: 'PUT',
    headers: { 'content-type': f.mime },
    body,
    signal: AbortSignal.timeout(120_000),
  });
  const id = String((await res.json() as Body).id ?? '');
  if (!id) throw new GoogleError('Google kept no file.');
  return id;
}

export async function bin(fetcher: typeof fetch, access: string, id: string): Promise<void> {
  try {
    const res = await ask(fetcher, `${API}/files/${encodeURIComponent(id)}?fields=id`, {
      method: 'PATCH',
      headers: { ...bearer(access), 'content-type': 'application/json' },
      body: '{"trashed": true}',
    });
    await res.body?.cancel();
  } catch (e) {
    if (e instanceof GoogleError && e.problem === 'gone') return;
    throw e;
  }
}

export function read(fetcher: typeof fetch, access: string, id: string): Promise<Response> {
  return ask(fetcher, `${API}/files/${encodeURIComponent(id)}?alt=media`, {
    headers: bearer(access),
    signal: AbortSignal.timeout(120_000),
  });
}
