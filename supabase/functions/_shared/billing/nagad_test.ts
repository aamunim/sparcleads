import { assert, assertEquals, assertRejects } from 'jsr:@std/assert@1';
import {
  constants,
  createPrivateKey,
  createPublicKey,
  createVerify,
  generateKeyPairSync,
  privateDecrypt,
  publicEncrypt,
} from 'node:crypto';
import { Buffer } from 'node:buffer';
import { dhakaStamp, NagadAdapter, orderId, pem } from './nagad.ts';
import { GatewayError } from './gateway.ts';

const PKCS1 = constants.RSA_PKCS1_PADDING;
const make = () =>
  generateKeyPairSync('rsa', {
    modulusLength: 2048,
    publicKeyEncoding: { type: 'spki', format: 'pem' },
    privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
  });
const bare = (p: string) => p.replace(/-----[A-Z ]+-----|\s/g, '');
const nagad = make();
const shop = make();
const ENV = {
  PLATFORM_NAGAD_BASE_URL: 'https://sandbox-ssl.mynagad.com/api/dfs',
  PLATFORM_NAGAD_MERCHANT_ID: '683002007104225',
  PLATFORM_NAGAD_PUBLIC_KEY: bare(nagad.publicKey),
  PLATFORM_NAGAD_PRIVATE_KEY: bare(shop.privateKey),
};
const REF = 'MDExMTE1NDk0MzYzOC42ODMwMDIwMDcxMDQyMjU+A/B=';

/** Plays Nagad: opens what we sent with its own key and checks our signature. */
function read(body: Record<string, string>): Record<string, string> {
  const plain = privateDecrypt(
    { key: createPrivateKey(nagad.privateKey), padding: PKCS1 },
    Buffer.from(body.sensitiveData, 'base64'),
  );
  assert(
    createVerify('RSA-SHA256').update(plain).verify(
      createPublicKey(shop.publicKey),
      Buffer.from(body.signature, 'base64'),
    ),
  );
  return JSON.parse(plain.toString());
}

function fake(answer: { page?: string; verify?: unknown; down?: boolean }) {
  const calls: { url: string; plain?: Record<string, string>; body?: Record<string, string> }[] =
    [];
  const fetcher = ((input: string | URL | Request, init?: RequestInit) => {
    if (answer.down) return Promise.reject(new TypeError('down'));
    const url = String(input);
    const body = init?.body ? JSON.parse(String(init.body)) : undefined;
    calls.push({ url, body, plain: body && read(body) });
    if (url.includes('/initialize/')) {
      return Promise.resolve(Response.json({
        sensitiveData: publicEncrypt(
          { key: createPublicKey(shop.publicKey), padding: PKCS1 },
          Buffer.from(JSON.stringify({ paymentReferenceId: REF, challenge: 'c-1' })),
        ).toString('base64'),
        signature: 's',
      }));
    }
    if (url.includes('/complete/')) {
      return Promise.resolve(Response.json({ status: 'Success', callBackUrl: answer.page }));
    }
    return Promise.resolve(Response.json(answer.verify));
  }) as typeof fetch;
  return { calls, adapter: NagadAdapter.fromEnv(ENV, fetcher)! };
}

Deno.test('no adapter without readable keys or with another address', () => {
  assertEquals(NagadAdapter.fromEnv({ ...ENV, PLATFORM_NAGAD_PRIVATE_KEY: 'abc' }, fetch), null);
  assertEquals(NagadAdapter.fromEnv({ ...ENV, PLATFORM_NAGAD_PUBLIC_KEY: '' }, fetch), null);
  assertEquals(
    NagadAdapter.fromEnv(
      { ...ENV, PLATFORM_NAGAD_BASE_URL: 'https://mynagad.com.evil.example' },
      fetch,
    ),
    null,
  );
  assert(NagadAdapter.fromEnv({ ...ENV, PLATFORM_NAGAD_PRIVATE_KEY: shop.privateKey }, fetch)); // PEM too
  assert(pem('YWJj', 'PUBLIC KEY').startsWith('-----BEGIN PUBLIC KEY-----\nYWJj\n'));
});

Deno.test('order ids are short, plain and never the same', () => {
  const a = orderId('INV-2026-00007');
  assert(/^[A-Za-z0-9]{10,20}$/.test(a));
  assert(a !== orderId('INV-2026-00007'));
  assertEquals(dhakaStamp(Date.UTC(2026, 11, 31, 20, 5, 6)), '20270101020506');
});

Deno.test('start: sealed for Nagad, signed by us, with the amount and the callback', async () => {
  const f = fake({ page: 'https://sandbox-ssl.mynagad.com/check-out/x' });
  const s = await f.adapter.start({
    invoiceNumber: 'INV-2026-00007',
    amount: 2100,
    callbackUrl: 'https://db.example/cb',
  });
  assertEquals(s, { paymentId: REF, redirectUrl: 'https://sandbox-ssl.mynagad.com/check-out/x' });
  const [a, b] = f.calls;
  assertEquals(a.plain!.merchantId, '683002007104225');
  assert(a.url.endsWith(`/check-out/initialize/683002007104225/${a.plain!.orderId}`));
  assertEquals(b.plain, {
    merchantId: '683002007104225',
    orderId: a.plain!.orderId,
    currencyCode: '050',
    amount: '2100.00',
    challenge: 'c-1',
  });
  assertEquals(b.body!.merchantCallbackURL, 'https://db.example/cb');
  assert(b.url.endsWith(encodeURIComponent(REF)));
});

Deno.test('start refuses a payment page that is not Nagad', async () => {
  const f = fake({ page: 'https://evil.example/' });
  await assertRejects(
    () => f.adapter.start({ invoiceNumber: 'A', amount: 1, callbackUrl: 'https://db.example' }),
    GatewayError,
    'unexpected',
  );
});

Deno.test('the payment number survives an unescaped plus sign', () => {
  const { adapter } = fake({});
  assertEquals(adapter.callbackPaymentId(new URLSearchParams(`payment_ref_id=${REF}`)), REF);
  assertEquals(adapter.callbackPaymentId(new URLSearchParams('payment_ref_id=<x>')), null);
});

Deno.test('only what verify says counts, whatever the callback claims', async () => {
  const said = new URLSearchParams('status=Success');
  const run = (verify: unknown) => fake({ verify }).adapter.confirm(REF, said);
  assertEquals(
    await run({
      status: 'Success',
      amount: '2100.00',
      merchantId: '683002007104225',
      issuerPaymentRefNo: '71VB1',
    }),
    { status: 'succeeded', amount: 2100, transactionId: '71VB1' },
  );
  assertEquals((await run({ status: 'Success', amount: '1', merchantId: 'x' })).status, 'pending');
  assertEquals((await run({ status: 'Aborted' })).status, 'failed');
  assertEquals((await run({ status: 'InProgress' })).status, 'pending');
  const e = await assertRejects(
    () => fake({ down: true }).adapter.confirm(REF, said),
    GatewayError,
  );
  assert(e.retryable);
});
