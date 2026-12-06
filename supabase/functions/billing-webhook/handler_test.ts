import { assertEquals } from 'jsr:@std/assert@1';
import { gatewayFromPath, handle } from './handler.ts';
import { BKASH_ENV, DB_ENV, fakeFetch } from '../_shared/billing/fake.ts';

const env = { ...DB_ENV, ...BKASH_ENV, PUBLIC_WEB_URL: 'https://app.example' };
const cb = (q: string) => new Request(`https://db.example/functions/v1/billing-webhook/bkash?${q}`);
const lookup = (over: Record<string, unknown> = {}) => () => ({
  token: 'tok123',
  number: 'INV-2026-00007',
  total: 2100,
  invoice_status: 'open',
  payment_status: 'pending',
  ...over,
});
const finished = (f: ReturnType<typeof fakeFetch>) =>
  f.calls.find((c) => c.url.endsWith('/rpc/billing_gateway_finish'))?.body as
    | Record<string, unknown>
    | undefined;

Deno.test('the gateway comes from the path', () => {
  assertEquals(gatewayFromPath(new URL('https://x/functions/v1/billing-webhook/bkash')), 'bkash');
  assertEquals(gatewayFromPath(new URL('https://x/functions/v1/billing-webhook/')), null);
});

Deno.test('a confirmed payment of the right amount is settled and the payer sent back', async () => {
  const f = fakeFetch({
    '/rpc/billing_gateway_lookup': lookup(),
    '/rpc/billing_gateway_finish': () => ({ invoice_status: 'paid' }),
    '/token/grant': () => ({ id_token: 't' }),
    '/checkout/execute': () => ({
      transactionStatus: 'Completed',
      trxID: 'BFX1',
      amount: '2100.00',
      merchantInvoiceNumber: 'INV-2026-00007',
    }),
  });
  const res = await handle(cb('paymentID=TR0011AB1&status=success'), { env, fetch: f.fetcher });
  assertEquals(res.status, 303);
  assertEquals(res.headers.get('location'), 'https://app.example/billing/tok123?pay=ok');
  assertEquals(finished(f), {
    p_ref: 'bkash:TR0011AB1',
    p_status: 'succeeded',
    p_amount: 2100,
    p_txn: 'BFX1',
    p_reason: null,
  });
});

Deno.test('a different amount is held for a person to check', async () => {
  const f = fakeFetch({
    '/rpc/billing_gateway_lookup': lookup(),
    '/rpc/billing_gateway_finish': () => ({}),
    '/token/grant': () => ({ id_token: 't' }),
    '/checkout/execute': () => ({ transactionStatus: 'Completed', trxID: 'BFX2', amount: '21.00' }),
  });
  const res = await handle(cb('paymentID=TR0011AB1&status=success'), { env, fetch: f.fetcher });
  assertEquals(res.headers.get('location'), 'https://app.example/billing/tok123?pay=check');
  assertEquals(finished(f)?.p_status, 'pending');
});

Deno.test('a cancelled payment is recorded as failed', async () => {
  const f = fakeFetch({
    '/rpc/billing_gateway_lookup': lookup(),
    '/rpc/billing_gateway_finish': () => ({}),
  });
  const res = await handle(cb('paymentID=TR0011AB1&status=cancel'), { env, fetch: f.fetcher });
  assertEquals(res.headers.get('location'), 'https://app.example/billing/tok123?pay=failed');
  assertEquals(finished(f)?.p_status, 'failed');
});

Deno.test('a payment already settled is not confirmed again', async () => {
  const f = fakeFetch({ '/rpc/billing_gateway_lookup': lookup({ payment_status: 'succeeded' }) });
  const res = await handle(cb('paymentID=TR0011AB1&status=success'), { env, fetch: f.fetcher });
  assertEquals(res.headers.get('location'), 'https://app.example/billing/tok123?pay=ok');
  assertEquals(f.calls.length, 1);
});

Deno.test('unknown payments and gateways are refused', async () => {
  const f = fakeFetch({ '/rpc/billing_gateway_lookup': () => null });
  assertEquals(
    (await handle(cb('paymentID=TR0011AB9&status=success'), { env, fetch: f.fetcher })).status,
    404,
  );
  assertEquals((await handle(cb('status=success'), { env, fetch: f.fetcher })).status, 400);
  const other = new Request(
    'https://db.example/functions/v1/billing-webhook/nagad?paymentID=TR0011AB1',
  );
  assertEquals((await handle(other, { env, fetch: f.fetcher })).status, 404);
});

Deno.test('when bKash does not answer the payment stays pending', async () => {
  const f = fakeFetch({
    '/rpc/billing_gateway_lookup': lookup(),
    '/rpc/billing_gateway_note': () => ({}),
    '/token/grant': () => new Error('network down'),
  });
  const res = await handle(cb('paymentID=TR0011AB1&status=success'), { env, fetch: f.fetcher });
  assertEquals(res.headers.get('location'), 'https://app.example/billing/tok123?pay=check');
  assertEquals(finished(f), undefined);
});
