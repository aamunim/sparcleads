import { assertEquals } from 'jsr:@std/assert@1';
import { handle, keyFrom } from './handler.ts';

const env = { SUPABASE_URL: 'https://db.example', SUPABASE_SERVICE_ROLE_KEY: 'service' };
const KEY = 'atk_abcdefghijklmnopqrstuvwxyz0123456789';

function fake(status: number, body: unknown) {
  const calls: Record<string, unknown>[] = [];
  const fetcher = ((_input: string | URL | Request, init?: RequestInit) => {
    calls.push(JSON.parse(String(init?.body)));
    return Promise.resolve(Response.json(body, { status }));
  }) as typeof fetch;
  return { calls, deps: { env, fetch: fetcher } };
}

const post = (body: string, headers: Record<string, string>) =>
  new Request('https://x/functions/v1/lead-api', { method: 'POST', headers, body });

Deno.test('the key is read from Bearer or X-Api-Key', () => {
  assertEquals(
    keyFrom(new Request('https://x', { headers: { authorization: `Bearer ${KEY}` } })),
    KEY,
  );
  assertEquals(keyFrom(new Request('https://x', { headers: { 'x-api-key': KEY } })), KEY);
  assertEquals(
    keyFrom(new Request('https://x', { headers: { authorization: 'Bearer nope' } })),
    null,
  );
});

Deno.test('a lead is passed on and 201 comes back', async () => {
  const f = fake(200, { id: 'l1', duplicate: false });
  const res = await handle(
    post(JSON.stringify({ name: 'Rahim', phone: '01300000301', course: 'BBA', secret: 'x' }), {
      authorization: `Bearer ${KEY}`,
      'content-type': 'application/json',
    }),
    f.deps,
  );
  assertEquals(res.status, 201);
  assertEquals(await res.json(), { id: 'l1', duplicate: false });
  assertEquals(f.calls[0], {
    p_key: KEY,
    p_lead: { name: 'Rahim', phone: '01300000301', course: 'BBA' },
  });
});

Deno.test('a form post works and a duplicate is 200', async () => {
  const f = fake(200, { id: 'l1', duplicate: true });
  const res = await handle(
    post('name=Rahim&phone=01300000301', {
      'x-api-key': KEY,
      'content-type': 'application/x-www-form-urlencoded',
    }),
    f.deps,
  );
  assertEquals(res.status, 200);
});

Deno.test('database errors become plain HTTP errors', async () => {
  for (
    const [code, status] of [['28000', 401], ['54000', 429], ['22023', 422], [
      'P0001',
      409,
    ]] as const
  ) {
    const f = fake(400, { code, message: 'no' });
    const res = await handle(
      post('{"phone": "01300000301"}', {
        authorization: `Bearer ${KEY}`,
        'content-type': 'application/json',
      }),
      f.deps,
    );
    assertEquals(res.status, status);
  }
});

Deno.test('no key, no phone, or not POST', async () => {
  const f = fake(200, {});
  assertEquals(
    (await handle(post('{}', { 'content-type': 'application/json' }), f.deps)).status,
    401,
  );
  assertEquals(
    (await handle(
      post('{"name": "A"}', { 'x-api-key': KEY, 'content-type': 'application/json' }),
      f.deps,
    )).status,
    422,
  );
  assertEquals((await handle(new Request('https://x', { method: 'GET' }), f.deps)).status, 405);
  assertEquals(f.calls.length, 0);
});
