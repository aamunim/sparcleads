import { assert, assertEquals } from 'jsr:@std/assert@1';
import { driveName, type Env, handle, runDrive } from './handler.ts';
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

const STORE = 'https://db.test/storage/v1/object/lead-media/';
const UP = 'https://www.googleapis.com/upload/drive/v3/files';
const one = {
  id: 'f1',
  path: 'i/l/files/f1.jpg',
  name: 'IMG_1.jpg',
  mime: 'image/jpeg',
  size: 3,
  again: false,
  paper: 'SSC marksheet',
  lead: 'l1',
  lead_name: 'Rima – 1111',
  lead_folder: null,
  papers_folder: null,
};
const batch = { ...work, do: 'files' as const, folder: 'root', files: [one], bin: [] as string[] };
const sent = (calls: Call[], name: string) =>
  calls.filter((c) => c.url === rpc(name)).map((c) => JSON.parse(c.body));

Deno.test('a paper goes into the folder Papers of its lead, under its own name', async () => {
  const n = net({
    [TOKEN]: { access_token: 'short' },
    [FILES]: { id: 'made' },
    [STORE]: new Response('abc'),
    [UP]: new Response('{}', { headers: { location: 'https://up.test/1' } }),
    'https://up.test/1': { id: 'g1' },
    [rpc('drive_file_done')]: null,
    [rpc('drive_done')]: null,
  });
  await runDrive(n.deps, { ...batch, files: [one, { ...one, id: 'f2' }] });
  const made = n.calls.filter((c) => c.method === 'POST' && c.url.startsWith(FILES)).map((c) =>
    JSON.parse(c.body)
  );
  assertEquals(made.map((m) => m.name), ['Rima – 1111', 'Papers']);
  assertEquals(made.map((m) => m.parents[0]), ['root', 'made']);
  assertEquals(
    JSON.parse(n.calls.find((c) => c.url.startsWith(UP))!.body).name,
    'SSC marksheet.jpg',
  );
  assertEquals(sent(n.calls, 'drive_file_done').map((x) => x.p_file), ['g1', 'g1']);
  assertEquals(driveName({ name: 'a.b.pdf', paper: null }), 'a.b.pdf');
});

Deno.test('a file that got there on an earlier try is not sent twice', async () => {
  const n = net({
    [TOKEN]: { access_token: 'short' },
    [`${FILES}?q=`]: { files: [{ id: 'old' }] },
    [rpc('drive_file_done')]: null,
    [rpc('drive_done')]: null,
  });
  await runDrive(n.deps, { ...batch, files: [{ ...one, again: true }] });
  assertEquals(sent(n.calls, 'drive_file_done')[0].p_file, 'old');
});

Deno.test('a full Drive stops the round; the other files wait', async () => {
  const n = net({
    [TOKEN]: { access_token: 'short' },
    [STORE]: new Response('abc'),
    [UP]: new Response(
      '{"error": {"message": "no space", "errors": [{"reason": "storageQuotaExceeded"}]}}',
      { status: 403 },
    ),
    [rpc('drive_file_done')]: null,
    [rpc('drive_done')]: null,
  });
  const there = { ...one, lead_folder: 'a', papers_folder: 'b' };
  await runDrive(n.deps, { ...batch, files: [there, { ...there, id: 'f2' }] });
  assertEquals(sent(n.calls, 'drive_file_done').map((x) => x.p_problem), ['full', 'full']);
  assertEquals(n.calls.filter((c) => c.url.startsWith(UP)).length, 1);
  assertEquals(sent(n.calls, 'drive_done')[0].p_problem, 'full');
});

Deno.test('removed files go into the bin of Drive; one that is gone already counts too', async () => {
  const n = net({
    [TOKEN]: { access_token: 'short' },
    [`${FILES}/x`]: {},
    [`${FILES}/y`]: new Response('{}', { status: 404 }),
    [rpc('drive_trashed')]: null,
    [rpc('drive_done')]: null,
  });
  await runDrive(n.deps, { ...batch, files: [], bin: ['x', 'y'] });
  assertEquals(sent(n.calls, 'drive_trashed')[0].p_files, ['x', 'y']);
});

const ID = 'f0000000-0000-4000-8000-000000000001';
const open = (deps: Parameters<typeof handle>[1]) =>
  handle(
    new Request(`https://f.test/drive/file?id=${ID}`, {
      headers: { authorization: 'Bearer person' },
    }),
    deps,
  );

Deno.test('a file opens only when the database says this person may', async () => {
  const no = net({ [rpc('lead_file_open')]: new Response('{"code": "P0002"}', { status: 400 }) });
  assertEquals((await open(no.deps)).status, 404);
  assertEquals(no.calls.length, 1);
  const yes = net({
    [rpc('lead_file_open')]: { id: ID, mime: 'image/jpeg' },
    [rpc('drive_file_where')]: { path: null, file: 'g1', tenant: 'i1', token: 'long' },
    [TOKEN]: { access_token: 'short' },
    [`${FILES}/g1`]: new Response('abc'),
  });
  const res = await open(yes.deps);
  assertEquals([res.headers.get('content-type'), await res.text()], ['image/jpeg', 'abc']);
});

Deno.test('opening notices a permission that was taken back', async () => {
  const n = net({
    [rpc('lead_file_open')]: { id: ID, mime: 'image/jpeg' },
    [rpc('drive_file_where')]: { path: null, file: 'g1', tenant: 'i1', token: 'long' },
    [TOKEN]: new Response('{"error": "invalid_grant"}', { status: 400 }),
    [rpc('drive_done')]: null,
  });
  assertEquals((await open(n.deps)).status, 409);
  assertEquals(sent(n.calls, 'drive_done')[0], {
    p_id: 'i1',
    p_do: 'files',
    p_error: 'Google: invalid_grant',
    p_problem: 'auth',
  });
});
