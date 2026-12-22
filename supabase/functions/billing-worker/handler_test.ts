import { assertEquals } from 'jsr:@std/assert@1';
import { type Deps, handle, runPending, runRefund } from './handler.ts';
import { BKASH_ENV, DB_ENV, fakeFetch } from '../_shared/billing/fake.ts';

const REFUND = {
  id: 'r1',
  gateway: 'bkash',
  payment_id: 'PAY1',
  txn: 'TRX1',
  amount: 400,
  reason: 'Wrong plan',
  number: 'INV-1',
};
const grant = { '/token/grant': () => ({ id_token: 'tok', statusCode: '0000' }) };

function setup(routes: Record<string, (b: Record<string, unknown>) => unknown>, env = {}) {
  const f = fakeFetch({ ...grant, '/rpc/gateway_refund_done': () => null, ...routes });
  const deps: Deps = {
    env: { ...DB_ENV, ...BKASH_ENV, ...env },
    fetch: f.fetcher,
    defer: () => {},
  };
  const sent = (end: string) => f.calls.filter((c) => c.url.endsWith(end)).map((c) => c.body);
  return { deps, sent };
}
const closed = (s: ReturnType<typeof setup>) =>
  s.sent('/rpc/gateway_refund_done')[0] as Record<string, unknown>;

Deno.test('a refund goes to bKash with its transaction and is closed with the reference', async () => {
  const s = setup({
    '/payment/refund': () => ({
      statusCode: '0000',
      refundTrxID: 'RF9',
      transactionStatus: 'Completed',
    }),
  });
  await runRefund(s.deps, REFUND);
  assertEquals(s.sent('/payment/refund'), [{
    paymentID: 'PAY1',
    trxID: 'TRX1',
    amount: '400.00',
    sku: 'INV-1',
    reason: 'Wrong plan',
  }]);
  assertEquals(closed(s).p_status, 'done');
  assertEquals(closed(s).p_reference, 'RF9');
});

Deno.test('a clear no is failed; no answer is unknown and never sent again', async () => {
  const no = setup({
    '/payment/refund': () => ({ statusCode: '2023', statusMessage: 'Insufficient Balance' }),
  });
  await runRefund(no.deps, REFUND);
  assertEquals([closed(no).p_status, closed(no).p_note], ['failed', 'Insufficient Balance']);
  const down = setup({ '/payment/refund': () => new TypeError('down') });
  await runRefund(down.deps, REFUND);
  assertEquals(closed(down).p_status, 'unknown');
  assertEquals(down.sent('/payment/refund').length, 1);
  const none = setup({}, { PLATFORM_BKASH_APP_KEY: '' });
  await runRefund(none.deps, REFUND);
  assertEquals(closed(none).p_status, 'failed');
});

Deno.test("an applicant's money goes back with the institution's keys, never with ours", async () => {
  const ok = {
    '/payment/refund': () => ({
      statusCode: '0000',
      refundTrxID: 'RF9',
      transactionStatus: 'Completed',
    }),
    '/rpc/fee_refund_done': () => null,
  };
  const keys = { app_key: 'inst-key', app_secret: 's', username: 'u', password: 'p' };
  const s = setup(ok);
  await runRefund(s.deps, { ...REFUND, live: true, keys }, 'fee');
  assertEquals((s.sent('/token/grant')[0] as Record<string, unknown>).app_key, 'inst-key');
  const done = s.sent('/rpc/fee_refund_done')[0] as Record<string, unknown>;
  assertEquals([done.p_status, done.p_reference], ['done', 'RF9']);
  assertEquals(s.sent('/rpc/gateway_refund_done'), []);
  const none = setup(ok);
  await runRefund(none.deps, { ...REFUND, live: true, keys: null }, 'fee');
  assertEquals(none.sent('/payment/refund'), []);
  assertEquals(
    (none.sent('/rpc/fee_refund_done')[0] as Record<string, unknown>).p_status,
    'failed',
  );
});

const PENDING = { scope: 'bill' as const, ref: 'bkash:PAY1', gateway: 'bkash' };
const lookup = {
  '/rpc/billing_gateway_lookup': () => ({
    number: 'INV-1',
    total: 1000,
    payment_status: 'pending',
  }),
  '/rpc/billing_gateway_finish': () => ({}),
};
const answer = (o: Record<string, unknown>) => ({
  '/checkout/execute': () => ({ merchantInvoiceNumber: 'INV-1', ...o }),
});

Deno.test('a payer who paid and closed the page is settled later', async () => {
  const s = setup({
    ...lookup,
    ...answer({ transactionStatus: 'Completed', trxID: 'T5', amount: '1000' }),
  });
  assertEquals(await runPending(s.deps, PENDING), true);
  assertEquals(s.sent('/rpc/billing_gateway_finish'), [{
    p_ref: 'bkash:PAY1',
    p_status: 'succeeded',
    p_amount: 1000,
    p_txn: 'T5',
    p_reason: null,
  }]);
});

Deno.test('a payer who gave up changes nothing, another amount waits for a person', async () => {
  const s = setup({ ...lookup, ...answer({ transactionStatus: 'Initiated' }) });
  assertEquals(await runPending(s.deps, PENDING), false);
  assertEquals(s.sent('/rpc/billing_gateway_finish'), []);
  const less = setup({
    ...lookup,
    ...answer({ transactionStatus: 'Completed', trxID: 'T5', amount: '10' }),
  });
  assertEquals(await runPending(less.deps, PENDING), false);
  assertEquals(
    (less.sent('/rpc/billing_gateway_finish')[0] as Record<string, unknown>).p_status,
    'pending',
  );
});

Deno.test('only the database wakes it', () => {
  const { deps } = setup({}, { PUSH_SEND_SECRET: 'worker-secret' });
  const go = (h: Record<string, string>) =>
    handle(new Request('https://x/billing-worker', { method: 'POST', headers: h }), deps).status;
  assertEquals(go({}), 401);
  assertEquals(go({ 'x-worker-secret': 'worker-secret' }), 202);
});
