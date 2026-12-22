import { assertEquals, assertStringIncludes } from 'jsr:@std/assert@1';
import { handle } from './handler.ts';
import { DB_ENV, fakeFetch } from '../_shared/billing/fake.ts';

const TOKEN = 'abcdefghijklmnopqrstuvwx';
const post = (body: string) =>
  new Request('https://db.example/functions/v1/fee-pay', { method: 'POST', body });
const keys = { app_key: 'inst-key', app_secret: 's', username: 'u', password: 'p' };
const begin = (over = {}) => () => ({
  number: 'PL0123456789ABCD',
  amount: 5000,
  gateway: 'bkash',
  live: true,
  keys,
  ...over,
});
const routes = {
  '/rpc/fee_pay_begin': begin(),
  '/rpc/fee_pay_started': () => null,
  '/token/grant': () => ({ id_token: 'tok' }),
  '/checkout/create': () => ({
    statusCode: '0000',
    paymentID: 'TR1abc',
    bkashURL: 'https://payment.bkash.com/redirect/tokenized/?paymentID=TR1abc',
  }),
};

Deno.test("the payer goes to bKash with the institution's own keys", async () => {
  const f = fakeFetch(routes);
  const res = await handle(post(`token=${TOKEN}`), { env: DB_ENV, fetch: f.fetcher });
  assertEquals(res.status, 303);
  assertStringIncludes(res.headers.get('location')!, 'paymentID=TR1abc');
  const grant = f.calls.find((c) => c.url.endsWith('/token/grant'))!;
  assertEquals(new URL(grant.url).host, 'tokenized.pay.bka.sh');
  assertEquals((grant.body as { app_key: string }).app_key, 'inst-key');
  const create = f.calls.find((c) => c.url.endsWith('/checkout/create'))!.body as {
    callbackURL: string;
  };
  assertEquals(create.callbackURL, 'https://db.example/functions/v1/fee-webhook/bkash');
  assertEquals(f.calls.find((c) => c.url.endsWith('/rpc/fee_pay_started'))!.body, {
    p_token: TOKEN,
    p_gateway: 'bkash',
    p_live: true,
    p_ref: 'bkash:TR1abc',
    p_amount: 5000,
  });
});

Deno.test('test mode uses the sandbox', async () => {
  const f = fakeFetch({ ...routes, '/rpc/fee_pay_begin': begin({ live: false }) });
  await handle(post(`token=${TOKEN}`), { env: DB_ENV, fetch: f.fetcher });
  const grant = f.calls.find((c) => c.url.endsWith('/token/grant'))!;
  assertEquals(new URL(grant.url).host, 'tokenized.sandbox.bka.sh');
});

Deno.test('a paid link, a bad token or missing keys start nothing', async () => {
  const paid = fakeFetch({
    ...routes,
    '/rpc/fee_pay_begin': () => Response.json({ code: 'P0002', message: 'x' }, { status: 400 }),
  });
  assertEquals(
    (await handle(post(`token=${TOKEN}`), { env: DB_ENV, fetch: paid.fetcher })).status,
    404,
  );
  const none = fakeFetch(routes);
  assertEquals((await handle(post('token=x'), { env: DB_ENV, fetch: none.fetcher })).status, 400);
  assertEquals(none.calls.length, 0);
  const noKeys = fakeFetch({ ...routes, '/rpc/fee_pay_begin': begin({ keys: {} }) });
  const res = await handle(post(`token=${TOKEN}`), { env: DB_ENV, fetch: noKeys.fetcher });
  assertEquals(res.status, 503);
  assertEquals(noKeys.calls.length, 1);
});
