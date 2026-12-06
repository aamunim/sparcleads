import { assertEquals, assertStringIncludes } from 'jsr:@std/assert@1';
import { handle } from './handler.ts';
import { BKASH_ENV, DB_ENV, fakeFetch } from '../_shared/billing/fake.ts';

const TOKEN = 'abcdefghijklmnopqrstuvwx';
const form = (body: string, headers: Record<string, string> = {}) =>
  new Request('https://db.example/functions/v1/billing-pay', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded', ...headers },
    body,
  });

const routes = {
  '/rpc/billing_gateway_begin': () => ({ number: 'INV-2026-00007', total: 2100 }),
  '/rpc/billing_gateway_started': () => ({ payment: 'p1', status: 'pending' }),
  '/token/grant': () => ({ id_token: 'tok' }),
  '/checkout/create': () => ({
    statusCode: '0000',
    paymentID: 'TR1',
    bkashURL: 'https://sandbox.payment.bkash.com/redirect/tokenized/?paymentID=TR1',
  }),
};

Deno.test('the payer is sent on to bKash and the payment is recorded as pending', async () => {
  const f = fakeFetch(routes);
  const res = await handle(form(`token=${TOKEN}&gateway=bkash`), {
    env: { ...DB_ENV, ...BKASH_ENV },
    fetch: f.fetcher,
  });
  assertEquals(res.status, 303);
  assertEquals(
    res.headers.get('location'),
    'https://sandbox.payment.bkash.com/redirect/tokenized/?paymentID=TR1',
  );
  const create = f.calls.find((c) => c.url.endsWith('/checkout/create'))!;
  assertEquals(
    (create.body as { callbackURL: string }).callbackURL,
    'https://db.example/functions/v1/billing-webhook/bkash',
  );
  const started = f.calls.find((c) => c.url.endsWith('/rpc/billing_gateway_started'))!;
  assertEquals(started.body, {
    p_token: TOKEN,
    p_gateway: 'bkash',
    p_ref: 'bkash:TR1',
    p_amount: 2100,
  });
  assertEquals(started.headers.authorization, 'Bearer service');
});

Deno.test('JSON callers get the address instead of a redirect', async () => {
  const f = fakeFetch(routes);
  const res = await handle(
    new Request('https://x', {
      method: 'POST',
      headers: { 'content-type': 'application/json', accept: 'application/json' },
      body: JSON.stringify({ token: TOKEN, gateway: 'bkash' }),
    }),
    { env: { ...DB_ENV, ...BKASH_ENV }, fetch: f.fetcher },
  );
  assertEquals(res.status, 200);
  assertStringIncludes((await res.json()).redirect, 'paymentID=TR1');
});

Deno.test('without the gateway secrets nothing is started', async () => {
  const f = fakeFetch(routes);
  const res = await handle(form(`token=${TOKEN}&gateway=bkash`), { env: DB_ENV, fetch: f.fetcher });
  assertEquals(res.status, 503);
  assertEquals(f.calls.length, 0);
});

Deno.test('a paid or unknown invoice is refused', async () => {
  const f = fakeFetch({
    ...routes,
    '/rpc/billing_gateway_begin': () =>
      Response.json({ code: 'P0002', message: 'Unknown invoice.' }, { status: 400 }),
  });
  const res = await handle(form(`token=${TOKEN}&gateway=bkash`), {
    env: { ...DB_ENV, ...BKASH_ENV },
    fetch: f.fetcher,
  });
  assertEquals(res.status, 404);
  assertEquals(f.calls.some((c) => c.url.includes('bka.sh')), false);
});

Deno.test('a bad token or GET is refused', async () => {
  const f = fakeFetch(routes);
  const deps = { env: { ...DB_ENV, ...BKASH_ENV }, fetch: f.fetcher };
  assertEquals((await handle(form('token=short&gateway=bkash'), deps)).status, 400);
  assertEquals((await handle(new Request('https://x'), deps)).status, 405);
});
