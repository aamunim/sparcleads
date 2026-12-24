import { assert, assertEquals } from 'jsr:@std/assert@1';
import { type Env, handle, runDrive } from './handler.ts';
import { SCOPE } from './google.ts';

const env: Env = {
  SUPABASE_URL: 'https://db.test',
  SUPABASE_SERVICE_ROLE_KEY: 'service',
  PUSH_SEND_SECRET: 'wake',
  GOOGLE_OAUTH_CLIENT_ID: 'client',
  GOOGLE_OAUTH_CLIENT_SECRET: 'hush',
};
const STATE = 'a'.repeat(64);
type Call = { url: string; method: string; body: string };

/** Answers by the start of the address; keeps every call. */
function net(answers: Record<string, unknown>) {
  const calls: Call[] = [];
  const fetcher = ((url: string, init: RequestInit = {}) => {
    calls.push({ url: String(url), method: init.method ?? 'GET', body: String(init.body ?? '') });
    const key =
      Object.keys(answers).filter((k) => String(url).startsWith(k)).sort((a, b) =>
        b.length - a.length
      )[0];
    if (!key) throw new Error(`no answer for ${url}`);
    const a = answers[key];
    if (a instanceof Response) return Promise.resolve(a.clone());
    return Promise.resolve(new Response(JSON.stringify(a), { status: 200 }));
  }) as typeof fetch;
  return { calls, deps: { env, fetch: fetcher, defer: () => {} } };
}
const rpc = (name: string) => `https://db.test/rest/v1/rpc/${name}`;
const TOKEN = 'https://oauth2.googleapis.com/token';
const ABOUT = 'https://www.googleapis.com/drive/v3/about';
const FILES = 'https://www.googleapis.com/drive/v3/files';
const user = { user: { emailAddress: 'office@test.invalid', permissionId: '42' } };
const work = {
  id: 'i1',
  do: 'check' as const,
  token: 'refresh',
  folder: null,
  folder_name: 'Test · Admission Tracker',
  revoke: true,
};

Deno.test('the link goes to Google once, asking only for files this app makes', async () => {
  const ok = net({ [rpc('drive_connect_open')]: true });
  const res = await handle(new Request(`https://f.test/drive/connect?state=${STATE}`), ok.deps);
  assertEquals(res.status, 302);
  const to = new URL(res.headers.get('location')!);
  assertEquals(to.searchParams.get('scope'), SCOPE);
  assertEquals(to.searchParams.get('access_type'), 'offline');
  assertEquals(to.searchParams.get('redirect_uri'), 'https://db.test/functions/v1/drive/callback');
  const used = net({ [rpc('drive_connect_open')]: false });
  assertEquals(
    (await handle(new Request(`https://f.test/drive/connect?state=${STATE}`), used.deps)).status,
    410,
  );
});

Deno.test('the way back shows the code and keeps the token out of sight', async () => {
  const n = net({
    [TOKEN]: { access_token: 'short', refresh_token: 'long', scope: SCOPE },
    [ABOUT]: user,
    [rpc('drive_connect_back')]: '123456',
  });
  const res = await handle(
    new Request(`https://f.test/drive/callback?code=c&state=${STATE}`),
    n.deps,
  );
  const body = await res.text();
  assert(body.includes('123456') && body.includes('office@test.invalid') && !body.includes('long'));
  assertEquals(JSON.parse(n.calls.at(-1)!.body).p_google, {
    account: '42',
    email: 'office@test.invalid',
    token: 'long',
  });
});

Deno.test('an empty Drive box on the page of Google is explained', async () => {
  const n = net({ [TOKEN]: { access_token: 'short', refresh_token: 'long', scope: 'openid' } });
  const res = await handle(
    new Request(`https://f.test/drive/callback?code=c&state=${STATE}`),
    n.deps,
  );
  assertEquals(res.status, 400);
  assertEquals(n.calls.length, 1);
});

Deno.test('the first check makes the folder; later ones keep it', async () => {
  const first = net({
    [TOKEN]: { access_token: 'short' },
    [ABOUT]: user,
    [FILES]: { id: 'folder1' },
    [rpc('drive_done')]: null,
  });
  await runDrive(first.deps, work);
  assertEquals(JSON.parse(first.calls.at(-1)!.body).p_folder, 'folder1');
  const again = net({
    [TOKEN]: { access_token: 'short' },
    [ABOUT]: user,
    [`${FILES}/folder1`]: { trashed: false },
    [rpc('drive_done')]: null,
  });
  await runDrive(again.deps, { ...work, folder: 'folder1' });
  assertEquals(again.calls.filter((c) => c.method === 'POST' && c.url.startsWith(FILES)).length, 0);
  const binned = net({
    [TOKEN]: { access_token: 'short' },
    [ABOUT]: user,
    [`${FILES}/folder1`]: { trashed: true },
    [`${FILES}?`]: { id: 'folder2' },
    [rpc('drive_done')]: null,
  });
  await runDrive(binned.deps, { ...work, folder: 'folder1' });
  assertEquals(JSON.parse(binned.calls.at(-1)!.body).p_folder, 'folder2');
});

Deno.test('a taken-back permission and a full Drive are told apart', async () => {
  const gone = net({
    [TOKEN]: new Response('{"error": "invalid_grant"}', { status: 400 }),
    [rpc('drive_done')]: null,
  });
  await runDrive(gone.deps, work);
  assertEquals(JSON.parse(gone.calls.at(-1)!.body).p_problem, 'auth');
  const full = net({
    [TOKEN]: { access_token: 'short' },
    [ABOUT]: { ...user, storageQuota: { limit: '10', usage: '10' } },
    [rpc('drive_done')]: null,
  });
  await runDrive(full.deps, work);
  assertEquals(JSON.parse(full.calls.at(-1)!.body).p_problem, 'full');
});

Deno.test('disconnecting gives the permission back, unless another institution uses the account', async () => {
  const REVOKE = 'https://oauth2.googleapis.com/revoke';
  const n = net({ [REVOKE]: {}, [rpc('drive_done')]: null });
  await runDrive(n.deps, { ...work, do: 'remove' });
  assertEquals(n.calls.map((c) => c.url), [REVOKE, rpc('drive_done')]);
  const shared = net({ [rpc('drive_done')]: null });
  await runDrive(shared.deps, { ...work, do: 'remove', revoke: false });
  assertEquals(shared.calls.length, 1);
});

Deno.test('only the database wakes the worker', async () => {
  const n = net({});
  const res = await handle(new Request('https://f.test/drive/work', { method: 'POST' }), n.deps);
  assertEquals(res.status, 401);
});
