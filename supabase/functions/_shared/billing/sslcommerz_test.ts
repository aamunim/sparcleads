import { assert, assertEquals, assertRejects } from 'jsr:@std/assert@1';
import { SslcommerzAdapter, transactionId } from './sslcommerz.ts';
import { GatewayError } from './gateway.ts';

const ENV = {
  PLATFORM_SSLCOMMERZ_BASE_URL: 'https://sandbox.sslcommerz.com',
  PLATFORM_SSLCOMMERZ_STORE_ID: 'shop1',
  PLATFORM_SSLCOMMERZ_STORE_PASSWORD: 'shop1@ssl',
};
const ID = 'INV202600007ABCDEF0123';

function fake(answer: unknown) {
  const calls: { url: string; form: URLSearchParams }[] = [];
  const fetcher = ((input: string | URL | Request, init?: RequestInit) => {
    calls.push({ url: String(input), form: new URLSearchParams(String(init?.body ?? '')) });
    if (answer instanceof Error) return Promise.reject(answer);
    return Promise.resolve(Response.json(answer));
  }) as typeof fetch;
  return { calls, adapter: SslcommerzAdapter.fromEnv(ENV, fetcher)! };
}

Deno.test('no adapter without the store or with another address', () => {
  assertEquals(SslcommerzAdapter.fromEnv({}, fetch), null);
  assertEquals(
    SslcommerzAdapter.fromEnv({
      ...ENV,
      PLATFORM_SSLCOMMERZ_BASE_URL: 'https://securepay.sslcommerz.com.evil.example',
    }, fetch),
    null,
  );
});

Deno.test('start opens a session and tells nobody who the payer is', async () => {
  const f = fake({
    status: 'SUCCESS',
    GatewayPageURL: 'https://sandbox.sslcommerz.com/EasyCheckOut/x',
  });
  const s = await f.adapter.start({
    invoiceNumber: 'INV-2026-00007',
    amount: 2100,
    callbackUrl: 'https://db.example/cb',
  });
  const form = f.calls[0].form;
  assert(/^INV202600007[0-9A-F]{10}$/.test(s.paymentId));
  assertEquals(form.get('tran_id'), s.paymentId);
  assertEquals(form.get('total_amount'), '2100.00');
  assertEquals(form.get('ipn_url'), 'https://db.example/cb');
  assertEquals(form.get('cus_email'), 'payer@example.com');
  assert(transactionId('x'.repeat(50)).length <= 30);
});

Deno.test('a refused session or a strange page starts nothing', async () => {
  const go = (a: unknown) =>
    fake(a).adapter.start({ invoiceNumber: 'A', amount: 1, callbackUrl: 'https://db.example' });
  await assertRejects(
    () => go({ status: 'FAILED', failedreason: 'Store Credential Error' }),
    GatewayError,
    'Credential',
  );
  await assertRejects(
    () => go({ status: 'SUCCESS', GatewayPageURL: 'https://evil.example/' }),
    GatewayError,
    'unexpected',
  );
});

Deno.test('only what SSLCommerz answers counts, whatever was posted', async () => {
  const said = new URLSearchParams(`status=VALID&tran_id=${ID}&amount=1`);
  const run = (element: unknown[], p = said) =>
    fake({ APIConnect: 'DONE', element }).adapter.confirm(ID, p);
  assertEquals(
    await run([
      { tran_id: ID, status: 'FAILED' },
      { tran_id: ID, status: 'VALID', amount: '2100.00', bank_tran_id: 'B77', risk_level: '0' },
    ]),
    { status: 'succeeded', amount: 2100, transactionId: 'B77' },
  );
  assertEquals((await run([])).status, 'pending');
  assertEquals((await run([{ tran_id: 'OTHER', status: 'VALID', amount: '1' }])).status, 'pending');
  assertEquals(
    (await run([{ tran_id: ID, status: 'VALID', amount: '9', bank_tran_id: 'B', risk_level: '1' }]))
      .status,
    'pending',
  );
  assertEquals((await run([], new URLSearchParams('status=CANCELLED'))).status, 'failed');
  assertEquals((await run([{ tran_id: ID, status: 'PENDING' }])).status, 'pending');
});

Deno.test('an error never carries the store password', async () => {
  const f = fake(new TypeError('failed https://…store_passwd=shop1@ssl'));
  const e = await assertRejects(
    () => f.adapter.confirm(ID, new URLSearchParams()),
    GatewayError,
  );
  assert(e.retryable && !e.message.includes('shop1'));
  assertEquals(f.adapter.callbackPaymentId(new URLSearchParams(`tran_id=${ID}`)), ID);
  assertEquals(f.adapter.callbackPaymentId(new URLSearchParams('tran_id=a:b')), null);
});

Deno.test('a refund: taken, refused, or not clear', async () => {
  const input = {
    paymentId: ID,
    transactionId: 'B77',
    amount: 400,
    reason: 'Wrong plan',
    invoiceNumber: 'INV-1',
  };
  const f = fake({ APIConnect: 'DONE', status: 'processing', refund_ref_id: 'RR1' });
  assertEquals(await f.adapter.refund(input), 'RR1');
  const q = new URL(f.calls[0].url).searchParams;
  assertEquals([q.get('bank_tran_id'), q.get('refund_amount')], ['B77', '400.00']);
  const no = await assertRejects(
    () => fake({ APIConnect: 'DONE', status: 'failed', errorReason: 'Over' }).adapter.refund(input),
    GatewayError,
    'Over',
  );
  assertEquals(no.retryable, false);
  const odd = await assertRejects(() => fake({}).adapter.refund(input), GatewayError);
  assertEquals(odd.retryable, true);
});
