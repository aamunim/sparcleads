import { assert, assertEquals } from 'jsr:@std/assert@1';
import { type Deps, eventsOf, handle, runLead, runPage } from './handler.ts';
import { DB_ENV } from '../_shared/billing/fake.ts';

type Call = { method: string; url: URL; auth: string; body: Record<string, unknown> };

// Not real keys: placeholders for a Facebook that is only pretended here.
const ENV = {
  ...DB_ENV,
  PLATFORM_META_APP_ID: '100',
  PLATFORM_META_APP_SECRET: 'app-secret',
  PLATFORM_META_VERIFY_TOKEN: 'verify-me',
  PUSH_SEND_SECRET: 'worker-secret',
};
const STATE = 'a'.repeat(64);

function setup(routes: Record<string, (c: Call) => unknown>, env = {}) {
  const calls: Call[] = [];
  const deps: Deps = {
    env: { ...ENV, ...env },
    defer: () => {},
    fetch: ((input: string, init?: RequestInit) => {
      const url = new URL(String(input));
      const c = {
        method: init?.method ?? 'GET',
        url,
        auth: new Headers(init?.headers).get('authorization') ?? '',
        body: init?.body ? JSON.parse(String(init.body)) : {},
      };
      calls.push(c);
      const key = Object.keys(routes).find((k) => url.pathname.endsWith(k));
      const out = key ? routes[key](c) : null;
      if (out instanceof Error) return Promise.reject(out);
      return Promise.resolve(out instanceof Response ? out : Response.json(out));
    }) as typeof fetch,
  };
  const sent = (end: string) => calls.filter((c) => c.url.pathname.endsWith(end));
  return { deps, calls, sent };
}
const get = (path: string) => new Request(`https://x/facebook-leads/${path}`);
const expired = () =>
  Response.json({ error: { message: 'Session has expired', code: 190 } }, { status: 400 });

async function signed(body: string, secret = 'app-secret') {
  const k = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const mac = new Uint8Array(await crypto.subtle.sign('HMAC', k, new TextEncoder().encode(body)));
  return new Request('https://x/facebook-leads/webhook', {
    method: 'POST',
    body,
    headers: {
      'x-hub-signature-256': 'sha256=' +
        [...mac].map((b) => b.toString(16).padStart(2, '0')).join(''),
    },
  });
}
const EVENT = JSON.stringify({
  object: 'page',
  entry: [{
    id: '9001',
    changes: [
      { field: 'leadgen', value: { leadgen_id: '5001', page_id: '9001', form_id: '7001' } },
      { field: 'feed', value: { page_id: '9001' } },
    ],
  }],
});

Deno.test('without the platform keys it says that it is off', async () => {
  const s = setup({}, { PLATFORM_META_APP_ID: '' });
  assertEquals((await handle(get('connect?state=' + STATE), s.deps)).status, 503);
});

Deno.test('connect goes to Facebook only with a word that the app made', async () => {
  const s = setup({ '/facebook_connect_open': () => true });
  const r = await handle(get('connect?state=' + STATE), s.deps);
  assertEquals(r.status, 302);
  const to = new URL(r.headers.get('location')!);
  assertEquals(to.host, 'www.facebook.com');
  assertEquals(to.searchParams.get('state'), STATE);
  assert(!to.href.includes('app-secret'));
  const no = setup({ '/facebook_connect_open': () => false });
  assertEquals((await handle(get('connect?state=' + STATE), no.deps)).status, 410);
  assertEquals((await handle(get('connect?state=x'), no.deps)).status, 410);
});

Deno.test('back from Facebook: the Pages are kept and only a code is shown', async () => {
  let n = 0;
  const s = setup({
    '/oauth/access_token': () => ({ access_token: n++ ? 'long' : 'short' }),
    '/me/accounts': () => ({ data: [{ id: '9001', name: 'College', access_token: 'page-token' }] }),
    '/facebook_connect_back': () => '123456',
  });
  const r = await handle(get(`callback?code=c&state=${STATE}`), s.deps);
  const body = await r.text();
  assert(body.includes('123456') && !body.includes('page-token'));
  assertEquals(s.sent('/me/accounts')[0].auth, 'Bearer long');
  assertEquals(s.sent('/facebook_connect_back')[0].body.p_pages, [
    { id: '9001', name: 'College', token: 'page-token' },
  ]);
  assertEquals((await handle(get('callback?error=access_denied'), s.deps)).status, 400);
});

Deno.test('the webhook answers the check and takes only signed news', async () => {
  const s = setup({ '/facebook_events': () => 1 });
  const ask = (t: string) =>
    handle(get(`webhook?hub.mode=subscribe&hub.verify_token=${t}&hub.challenge=77`), s.deps);
  assertEquals(await (await ask('verify-me')).text(), '77');
  assertEquals((await ask('other')).status, 403);
  assertEquals((await handle(await signed(EVENT, 'wrong'), s.deps)).status, 401);
  assertEquals(s.calls.length, 0);
  assertEquals((await handle(await signed(EVENT), s.deps)).status, 200);
  assertEquals(s.sent('/facebook_events')[0].body.p_events, [
    { page_id: '9001', form_id: '7001', leadgen_id: '5001' },
  ]);
  assertEquals(eventsOf({ object: 'user', entry: [] }), []);
});

Deno.test('a lead is read with the Page token and saved', async () => {
  const s = setup({
    '/5001': () => ({ id: '5001', form_id: '7001', field_data: [] }),
    '/facebook_lead_save': () => 'new',
  });
  await runLead(s.deps, { leadgen_id: '5001', page_id: '9001', token: 'page-token' });
  const c = s.sent('/5001')[0];
  assertEquals(c.auth, 'Bearer page-token');
  assert(!c.url.href.includes('page-token') && c.url.searchParams.get('appsecret_proof'));
  assertEquals(s.sent('/facebook_lead_save')[0].body.p_page, '9001');
});

Deno.test('an ended sign-in is told apart from a bad moment', async () => {
  const s = setup({ '/5001': expired, '/facebook_lead_failed': () => null });
  await runLead(s.deps, { leadgen_id: '5001', page_id: '9001', token: 't' });
  assertEquals(s.sent('/facebook_lead_failed')[0].body.p_auth, true);
  const down = setup({ '/5001': () => new TypeError('t'), '/facebook_lead_failed': () => null });
  await runLead(down.deps, { leadgen_id: '5001', page_id: '9001', token: 't' });
  assertEquals(down.sent('/facebook_lead_failed')[0].body.p_auth, false);
});

Deno.test('a new Page: subscribe, read the forms; missed leads page by page', async () => {
  let n = 0;
  const s = setup({
    '/9001/subscribed_apps': () => ({ success: true }),
    '/9001/leadgen_forms': () => ({
      data: [{ id: '7001', name: 'Form', questions: [{ key: 'gpa', label: 'GPA?', id: 'x' }] }],
    }),
    '/7001/leads': () =>
      n++
        ? { data: [{ id: '3' }] }
        : { data: [{ id: '1' }, { id: '2' }], paging: { next: 'u', cursors: { after: 'A' } } },
    '/facebook_lead_save': () => 'new',
    '/facebook_page_done': () => null,
  });
  await runPage(s.deps, { page_id: '9001', token: 't', todo: ['subscribe', 'forms', 'missed'] });
  assertEquals(s.sent('/subscribed_apps')[0].method, 'POST');
  assertEquals(s.sent('/facebook_page_done').map((c) => c.body.p_do), [
    'subscribe',
    'forms',
    'missed',
  ]);
  assertEquals(s.sent('/facebook_page_done')[1].body.p_forms, [
    { id: '7001', name: 'Form', questions: [{ key: 'gpa', label: 'GPA?' }] },
  ]);
  assertEquals(s.sent('/facebook_lead_save').length, 3);
  assertEquals(s.sent('/7001/leads')[1].url.searchParams.get('after'), 'A');
});

Deno.test('only the database wakes the worker', async () => {
  const s = setup({});
  const go = (h: Record<string, string>) =>
    handle(new Request('https://x/facebook-leads/work', { method: 'POST', headers: h }), s.deps);
  assertEquals((await go({})).status, 401);
  assertEquals((await go({ 'x-worker-secret': 'worker-secret' })).status, 202);
});
