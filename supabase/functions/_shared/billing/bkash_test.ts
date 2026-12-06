import { assertEquals, assertRejects } from 'jsr:@std/assert@1';
import { BkashAdapter } from './bkash.ts';
import { adapterFor, GatewayError, sameAmount } from './gateway.ts';
import { BKASH_ENV, fakeFetch } from './fake.ts';

const grant = { '/token/grant': () => ({ id_token: 'tok', statusCode: '0000' }) };

Deno.test('no adapter without all the secrets or with a non-bKash address', () => {
  const { fetcher } = fakeFetch({});
  assertEquals(adapterFor('bkash', {}, fetcher), null);
  assertEquals(adapterFor('bkash', { ...BKASH_ENV, PLATFORM_BKASH_PASSWORD: '' }, fetcher), null);
  assertEquals(
    adapterFor('bkash', { ...BKASH_ENV, PLATFORM_BKASH_BASE_URL: 'https://evil.example' }, fetcher),
    null,
  );
  assertEquals(adapterFor('bkash', BKASH_ENV, fetcher)?.name, 'bkash');
  assertEquals(adapterFor('nagad', BKASH_ENV, fetcher), null);
});

Deno.test('start grants a token and creates a sale for the invoice', async () => {
  const f = fakeFetch({
    ...grant,
    '/checkout/create': () => ({
      statusCode: '0000',
      paymentID: 'TR0011abc',
      bkashURL: 'https://sandbox.payment.bkash.com/redirect/tokenized/?paymentID=TR0011abc',
    }),
  });
  const a = BkashAdapter.fromEnv(BKASH_ENV, f.fetcher)!;
  const s = await a.start({
    invoiceNumber: 'INV-2026-00007',
    amount: 2100,
    callbackUrl: 'https://db.example/cb',
  });
  assertEquals(s.paymentId, 'TR0011abc');
  assertEquals(f.calls[0].headers.username, 'user');
  assertEquals(f.calls[0].body, { app_key: 'app-key', app_secret: 'app-secret' });
  assertEquals(f.calls[1].headers.authorization, 'tok');
  assertEquals(f.calls[1].headers['x-app-key'], 'app-key');
  assertEquals(f.calls[1].body, {
    mode: '0011',
    payerReference: 'INV-2026-00007',
    callbackURL: 'https://db.example/cb',
    amount: '2100.00',
    currency: 'BDT',
    intent: 'sale',
    merchantInvoiceNumber: 'INV-2026-00007',
  });
});

Deno.test('start refuses a payment page that is not bKash', async () => {
  const f = fakeFetch({
    ...grant,
    '/checkout/create': () => ({
      statusCode: '0000',
      paymentID: 'P1',
      bkashURL: 'https://evil.example/pay',
    }),
  });
  const a = BkashAdapter.fromEnv(BKASH_ENV, f.fetcher)!;
  await assertRejects(
    () => a.start({ invoiceNumber: 'INV-1', amount: 10, callbackUrl: 'x' }),
    GatewayError,
  );
});

Deno.test('a cancel or failure on the callback is a failure without calling bKash', async () => {
  const f = fakeFetch({});
  const a = BkashAdapter.fromEnv(BKASH_ENV, f.fetcher)!;
  assertEquals((await a.confirm('P1', new URLSearchParams('status=cancel'))).status, 'failed');
  assertEquals((await a.confirm('P1', new URLSearchParams('status=failure'))).status, 'failed');
  assertEquals(f.calls.length, 0);
});

Deno.test('success on the callback is confirmed by executing the payment', async () => {
  const f = fakeFetch({
    ...grant,
    '/checkout/execute': () => ({
      transactionStatus: 'Completed',
      trxID: 'BFX123',
      amount: '2100.00',
      merchantInvoiceNumber: 'INV-2026-00007',
    }),
  });
  const a = BkashAdapter.fromEnv(BKASH_ENV, f.fetcher)!;
  const o = await a.confirm('P1', new URLSearchParams('paymentID=P1&status=success'));
  assertEquals(o, {
    status: 'succeeded',
    transactionId: 'BFX123',
    amount: 2100,
    invoiceNumber: 'INV-2026-00007',
  });
});

Deno.test('when execute does not answer, the status is queried', async () => {
  const f = fakeFetch({
    ...grant,
    '/checkout/execute': () => new Response('bad gateway', { status: 502 }),
    '/payment/status': () => ({ transactionStatus: 'Completed', trxID: 'BFX9', amount: '50.00' }),
  });
  const a = BkashAdapter.fromEnv(BKASH_ENV, f.fetcher)!;
  const o = await a.confirm('P1', new URLSearchParams('status=success'));
  assertEquals(o.status, 'succeeded');
  assertEquals(o.transactionId, 'BFX9');
  assertEquals(f.calls.map((c) => c.url.split('/checkout/')[1]), [
    'token/grant',
    'execute',
    'payment/status',
  ]);
});

Deno.test('a callback saying success is not believed when bKash says otherwise', async () => {
  const f = fakeFetch({
    ...grant,
    '/checkout/execute': () => ({
      transactionStatus: 'Failed',
      statusMessage: 'Insufficient balance',
    }),
  });
  const a = BkashAdapter.fromEnv(BKASH_ENV, f.fetcher)!;
  const o = await a.confirm('P1', new URLSearchParams('status=success'));
  assertEquals(o.status, 'failed');
  assertEquals(o.reason, 'Insufficient balance');
});

Deno.test('amounts match to the paisa', () => {
  assertEquals(sameAmount(2100, 2100), true);
  assertEquals(sameAmount(2099.99, 2100), false);
  assertEquals(sameAmount(undefined, 2100), false);
});
