import { assertEquals } from 'jsr:@std/assert@1';
import { handle } from './handler.ts';
import { DB_ENV, fakeFetch } from '../_shared/billing/fake.ts';

const env = { ...DB_ENV, PUBLIC_WEB_URL: 'https://app.example' };
const cb = (q = 'paymentID=TR0011AB1&status=success', gw = 'bkash') =>
  new Request(`https://db.example/functions/v1/fee-webhook/${gw}?${q}`);
const keys = { app_key: 'inst-key', app_secret: 's', username: 'u', password: 'p' };
const lookup = (over: Record<string, unknown> = {}) => () => ({
  token: 'tok123',
  number: 'PL0123456789ABCD',
  amount: 5000,
  status: 'pending',
  live: true,
  keys,
  ...over,
});
const paid = (over = {}) => () => ({
  transactionStatus: 'Completed',
  trxID: 'BFX1',
  amount: '5000.00',
  merchantInvoiceNumber: 'PL0123456789ABCD',
  ...over,
});
const run = async (routes: Parameters<typeof fakeFetch>[0], req = cb()) => {
  const f = fakeFetch({
    '/rpc/fee_pay_lookup': lookup(),
    '/rpc/fee_pay_finish': () => 'succeeded',
    '/token/grant': () => ({ id_token: 't' }),
    ...routes,
  });
  const res = await handle(req, { env, fetch: f.fetcher });
  const done = f.calls.find((c) => c.url.endsWith('/rpc/fee_pay_finish'))?.body as
    | Record<string, unknown>
    | undefined;
  return { res, to: res.headers.get('location'), done, calls: f.calls };
};

Deno.test('a confirmed payment is recorded and the payer goes back to the pay page', async () => {
  const r = await run({ '/checkout/execute': paid() });
  assertEquals(r.to, 'https://app.example/pay/tok123?pay=ok');
  assertEquals(r.done, {
    p_ref: 'bkash:TR0011AB1',
    p_status: 'succeeded',
    p_amount: 5000,
    p_txn: 'BFX1',
    p_reason: null,
  });
});

Deno.test('another amount is handed on, and the payer is told it is being checked', async () => {
  const r = await run({ '/checkout/execute': paid({ amount: '50.00' }) });
  assertEquals(r.to, 'https://app.example/pay/tok123?pay=check');
  assertEquals([r.done?.p_status, r.done?.p_amount], ['succeeded', 50]);
});

Deno.test('a payment for another number waits for a person', async () => {
  const r = await run({ '/checkout/execute': paid({ merchantInvoiceNumber: 'PLXX' }) });
  assertEquals(r.to, 'https://app.example/pay/tok123?pay=check');
  assertEquals(r.done?.p_status, 'pending');
});

Deno.test('a success in the callback is not believed', async () => {
  const r = await run({ '/checkout/execute': () => ({ transactionStatus: 'Failed' }) });
  assertEquals(r.to, 'https://app.example/pay/tok123?pay=failed');
  assertEquals(r.done?.p_status, 'failed');
});

Deno.test('a payment that is already done is not asked about again', async () => {
  const r = await run({ '/rpc/fee_pay_lookup': lookup({ status: 'succeeded' }) });
  assertEquals(r.to, 'https://app.example/pay/tok123?pay=ok');
  assertEquals(r.calls.length, 1);
});

Deno.test('when the gateway does not answer, the payment stays pending', async () => {
  const r = await run({ '/token/grant': () => new Response('down', { status: 503 }) });
  assertEquals(r.to, 'https://app.example/pay/tok123?pay=check');
  assertEquals(r.done?.p_status, 'pending');
});

Deno.test('unknown gateways and payments', async () => {
  assertEquals((await run({}, cb('x=1', 'nope'))).res.status, 404);
  assertEquals((await run({}, cb('x=1'))).res.status, 400);
  assertEquals((await run({ '/rpc/fee_pay_lookup': () => null })).res.status, 404);
});

Deno.test("Nagad's return is read without anybody's keys", async () => {
  const r = await run(
    { '/rpc/fee_pay_lookup': () => null },
    cb('payment_ref_id=MDExMTE1NDk=', 'nagad'),
  );
  assertEquals(await r.res.text(), 'Unknown payment.');
});
