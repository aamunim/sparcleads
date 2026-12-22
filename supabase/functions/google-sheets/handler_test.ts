import { assert, assertEquals } from 'jsr:@std/assert@1';
import { caller, type Deps, handle, OUT_TAB, range, run, type Work, work } from './handler.ts';
import { DB_ENV } from '../_shared/billing/fake.ts';

type Seen = { method: string; url: string; body: Record<string, unknown> };

function setup(routes: [string, (s: Seen) => unknown][]) {
  const calls: Seen[] = [];
  const deps: Deps = {
    env: DB_ENV,
    defer: () => {},
    fetch: ((input: string, init?: RequestInit) => {
      const url = decodeURIComponent(String(input));
      const raw = init?.body;
      const s = {
        method: init?.method ?? 'GET',
        url,
        body: typeof raw === 'string' ? JSON.parse(raw) : {},
      };
      calls.push(s);
      const hit = routes.find(([k]) => url.includes(k));
      const out = hit ? hit[1](s) : null;
      return Promise.resolve(out instanceof Response ? out : Response.json(out));
    }) as typeof fetch,
  };
  const sent = (part: string) => calls.filter((c) => c.url.includes(part));
  return { deps, calls, sent, call: caller(deps, 'token', 'robot@example.iam') };
}
const job = (o: Partial<Work>): Work => ({
  id: 'k1',
  direction: 'in',
  sheet_id: 'SHEET',
  tab: 'Answers',
  do: 'run',
  ...o,
});
const META = {
  properties: { title: 'Form' },
  sheets: [{ properties: { title: 'Answers' } }, { properties: { title: OUT_TAB } }],
};

Deno.test('a tab name is quoted', () => {
  assertEquals(decodeURIComponent(range("Asha's", 'A1:B2')), "'Asha''s'!A1:B2");
});

Deno.test('opening shows the tabs and the header, never our own tab', async () => {
  const s = setup([
    ['/values/', () => ({ values: [['Timestamp', 'Name', 'Mobile']] })],
    ['?fields=', () => META],
    ['/rpc/sheet_opened', () => null],
  ]);
  await run(s.deps, s.call, job({ do: 'open', tab: null }));
  assertEquals(s.sent('/rpc/sheet_opened')[0].body, {
    p_id: 'k1',
    p_title: 'Form',
    p_tabs: ['Answers'],
    p_tab: 'Answers',
    p_headers: ['Timestamp', 'Name', 'Mobile'],
  });
});

Deno.test('rows go in parts and stop when the database has enough', async () => {
  const rows = Array.from({ length: 1200 }, (_, i) => [String(i), 'N', '0130000' + i]);
  let n = 0;
  const s = setup([
    ['/values/', () => ({ values: [['T', 'Name', 'Mobile'], ...rows] })],
    ['/rpc/sheet_rows_in', () => ({ new: 10, again: 1, waiting: 1, more: ++n === 2 })],
    ['/rpc/sheet_done', () => null],
  ]);
  await run(s.deps, s.call, job({}));
  assertEquals(s.sent('/rpc/sheet_rows_in').map((c) => (c.body.p_rows as unknown[]).length), [
    500,
    500,
  ]);
  assertEquals(s.sent('/rpc/sheet_done')[0].body, {
    p_id: 'k1',
    p_count: 22,
    p_waiting: 2,
    p_more: true,
  });
});

Deno.test('leads are written to our own tab as plain text', async () => {
  const s = setup([
    [':clear', () => ({})],
    [':append', () => ({})],
    ['?fields=', () => ({ ...META, sheets: META.sheets.slice(0, 1) })],
    [':batchUpdate', () => ({})],
    ['/rpc/sheet_columns_of', () => ['name', 'stage']],
    ['/rpc/sheet_rows_out', () => [['=1+1', 'New']]],
    ['/rpc/sheet_done', () => null],
  ]);
  await run(s.deps, s.call, job({ direction: 'out', tab: null }));
  assertEquals(s.sent(':batchUpdate').length, 1);
  const w = s.sent(':append')[0];
  assert(w.url.includes(`'${OUT_TAB}'!A1`) && w.url.includes('valueInputOption=RAW'));
  assertEquals(w.body.values, [['Name', 'Stage'], ['=1+1', 'New']]);
  assert(s.calls.filter((c) => c.url.includes('/values/')).every((c) => c.url.includes(OUT_TAB)));
  assertEquals(s.sent('/rpc/sheet_done')[0].body.p_count, 1);
});

Deno.test('nothing is cleared when the leads cannot be read', async () => {
  const s = setup([
    ['/rpc/sheet_columns_of', () => ['name']],
    ['/rpc/sheet_rows_out', () => Response.json({ message: 'no right' }, { status: 403 })],
    ['/rpc/sheet_done', () => null],
  ]);
  await run(s.deps, s.call, job({ direction: 'out' }));
  assertEquals(s.sent(':clear').length, 0);
  assertEquals(s.sent('/rpc/sheet_done')[0].body.p_error, 'no right');
});

Deno.test('a sheet that is not shared says with whom to share it', async () => {
  const s = setup([
    ['?fields=', () => Response.json({ error: { message: 'denied' } }, { status: 403 })],
    ['/rpc/sheet_done', () => null],
  ]);
  await run(s.deps, s.call, job({ do: 'open' }));
  assertEquals(
    s.sent('/rpc/sheet_done')[0].body.p_error,
    'Share the sheet with robot@example.iam as an editor.',
  );
});

Deno.test('it signs in only when there is work', async () => {
  const pair = await crypto.subtle.generateKey(
    {
      name: 'RSASSA-PKCS1-v1_5',
      modulusLength: 2048,
      publicExponent: new Uint8Array([1, 0, 1]),
      hash: 'SHA-256',
    },
    true,
    ['sign', 'verify'],
  );
  const der = new Uint8Array(await crypto.subtle.exportKey('pkcs8', pair.privateKey));
  const account = {
    client_email: 'robot@example.iam',
    private_key: btoa(String.fromCharCode(...der)),
  };
  const idle = setup([['/rpc/sheets_claim', () => []]]);
  await work(idle.deps, account);
  assertEquals(idle.calls.length, 1);
  assertEquals(idle.calls[0].body, { p_email: 'robot@example.iam' });
  const busy = setup([
    ['/rpc/sheets_claim', () => [job({ do: 'open' })]],
    ['oauth2.googleapis.com', () => ({ access_token: 'tok' })],
    ['/values/', () => ({ values: [['Name']] })],
    ['?fields=', () => META],
    ['/rpc/sheet_opened', () => null],
  ]);
  await work(busy.deps, account);
  assertEquals(busy.sent('/rpc/sheet_opened').length, 1);
});

Deno.test('only the database wakes it', () => {
  const { deps } = setup([]);
  deps.env = { ...DB_ENV, PUSH_SEND_SECRET: 'worker-secret' };
  const go = (h: Record<string, string>) =>
    handle(new Request('https://x/google-sheets', { method: 'POST', headers: h }), deps).status;
  assertEquals(go({}), 401);
  assertEquals(go({ 'x-worker-secret': 'worker-secret' }), 200);
});
