// fee-webhook/<gateway>: where the gateway sends an applicant back after paying. The callback is never
// believed: we ask the gateway with the institution's keys, then record the result (idempotent) and
// send the payer back to the pay page.

import { sameAmount } from '../_shared/billing/gateway.ts';
import { feeAdapter, feeReader } from '../_shared/billing/fees.ts';
import { type DbEnv, rpc } from '../_shared/billing/db.ts';

export type Deps = { env: DbEnv & { PUBLIC_WEB_URL?: string }; fetch: typeof fetch };

type Lookup = {
  token: string;
  number: string;
  amount: number;
  status: string;
  live: boolean;
  keys: Record<string, unknown> | null;
};
type Result = 'ok' | 'failed' | 'check';

const SAY: Record<Result, [string, string]> = {
  ok: ['পরিশোধ হয়েছে। পাতাটি বন্ধ করতে পারেন।', 'Payment received. You can close this page.'],
  failed: ['পরিশোধ হয়নি।', 'The payment did not go through.'],
  check: [
    'পরিশোধটি যাচাই হচ্ছে, শীঘ্রই নিশ্চিত করা হবে।',
    'We are checking this payment and will confirm it soon.',
  ],
};

function back(deps: Deps, token: string, result: Result): Response {
  const base = deps.env.PUBLIC_WEB_URL?.replace(/\/+$/, '');
  if (base) {
    return new Response(null, {
      status: 303,
      headers: { location: `${base}/pay/${token}?pay=${result}`, 'cache-control': 'no-store' },
    });
  }
  const [bn, en] = SAY[result];
  return new Response(
    `<!doctype html><html lang="bn"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>পরিশোধ</title>` +
      `<body style="font-family:system-ui;margin:2rem;max-width:36rem"><p>${bn}</p><p lang="en">${en}</p></body></html>`,
    { headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store' } },
  );
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method !== 'GET' && req.method !== 'POST') return new Response(null, { status: 405 });
  const url = new URL(req.url);
  const gateway = url.pathname.match(/fee-webhook\/([a-z]{2,20})\/?$/)?.[1];
  const reader = gateway ? feeReader(gateway, deps.fetch) : null;
  if (!gateway || !reader) return new Response('Unknown gateway.', { status: 404 });
  const params = new URLSearchParams(url.search);
  if (req.method === 'POST' && (req.headers.get('content-type') ?? '').includes('form')) {
    for (const [k, v] of new URLSearchParams((await req.text()).slice(0, 8192))) params.set(k, v);
  }
  const paymentId = reader.callbackPaymentId(params);
  if (!paymentId) return new Response('No payment.', { status: 400 });
  const ref = `${gateway}:${paymentId}`;
  let found: Lookup | null;
  try {
    found = await rpc<Lookup | null>(deps.env, deps.fetch, 'fee_pay_lookup', { p_ref: ref });
  } catch (e) {
    console.error('fee-webhook lookup', e instanceof Error ? e.message : e);
    return new Response('Try again.', { status: 500 });
  }
  if (!found) return new Response('Unknown payment.', { status: 404 });
  if (found.status === 'succeeded') return back(deps, found.token, 'ok');
  const adapter = feeAdapter(gateway, found.live, found.keys, deps.fetch);
  if (!adapter) return back(deps, found.token, 'check');

  let status: 'succeeded' | 'failed' | 'pending';
  let amount: number | null = null;
  let txn: string | null = null;
  let reason: string | null = null;
  try {
    const o = await adapter.confirm(paymentId, params);
    status = o.status;
    amount = o.amount ?? null;
    txn = o.transactionId ?? null;
    reason = o.reason ?? null;
    if (status === 'succeeded' && (amount === null || txn === null)) {
      status = 'pending';
      reason = 'The gateway did not say the amount; check by hand.';
    } else if (status === 'succeeded' && o.invoiceNumber && o.invoiceNumber !== found.number) {
      status = 'pending';
      reason = `Number ${o.invoiceNumber} does not match ${found.number}; check by hand.`;
    }
  } catch (e) {
    status = 'pending';
    reason = (e instanceof Error ? e.message : String(e)).slice(0, 200);
    console.error('fee-webhook confirm', gateway, reason);
  }
  try {
    // another amount is passed on as it is: the database keeps it for the admins and makes no receipt
    await rpc(deps.env, deps.fetch, 'fee_pay_finish', {
      p_ref: ref,
      p_status: status,
      p_amount: amount,
      p_txn: txn,
      p_reason: reason,
    });
  } catch (e) {
    console.error('fee-webhook finish', e instanceof Error ? e.message : e);
    return back(deps, found.token, 'check');
  }
  if (status === 'succeeded' && !sameAmount(amount ?? undefined, Number(found.amount))) {
    return back(deps, found.token, 'check');
  }
  return back(
    deps,
    found.token,
    status === 'succeeded' ? 'ok' : status === 'failed' ? 'failed' : 'check',
  );
}
