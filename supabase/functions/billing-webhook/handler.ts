// billing-webhook/<gateway>: where the gateway sends the payer back (and, for gateways that have
// one, its server notice). We find our pending payment by the gateway's payment id, confirm the
// result with the gateway ourselves, check the amount and invoice number, settle it in the
// database (idempotent by gateway_ref) and send the payer back to the invoice page.

import {
  adapterFor,
  type GatewayEnv,
  GatewayError,
  sameAmount,
} from '../_shared/billing/gateway.ts';
import '../_shared/billing/bkash.ts';
import { type DbEnv, rpc } from '../_shared/billing/db.ts';

export type Deps = { env: DbEnv & GatewayEnv & { PUBLIC_WEB_URL?: string }; fetch: typeof fetch };

type Lookup = {
  token: string;
  number: string;
  total: number;
  invoice_status: string;
  payment_status: string;
};

function back(deps: Deps, token: string | null, result: 'ok' | 'failed' | 'check'): Response {
  const base = deps.env.PUBLIC_WEB_URL?.replace(/\/+$/, '');
  if (base && token) {
    return new Response(null, {
      status: 303,
      headers: { location: `${base}/billing/${token}?pay=${result}`, 'cache-control': 'no-store' },
    });
  }
  const text = {
    ok: ['Payment received. You can close this page.', 'পেমেন্ট পাওয়া গেছে। পেজটি বন্ধ করতে পারেন।'],
    failed: [
      'The payment did not go through. Nothing was charged.',
      'পেমেন্ট হয়নি। কোনো টাকা কাটা হয়নি।',
    ],
    check: [
      'We are checking this payment and will confirm it soon.',
      'পেমেন্টটি যাচাই হচ্ছে, শীঘ্রই নিশ্চিত করা হবে।',
    ],
  }[result];
  return new Response(
    `<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Payment</title>` +
      `<body style="font-family:system-ui;margin:2rem;max-width:36rem"><p>${
        text[0]
      }</p><p lang="bn">${text[1]}</p></body>`,
    {
      status: 200,
      headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store' },
    },
  );
}

export function gatewayFromPath(url: URL): string | null {
  const m = url.pathname.match(/billing-webhook\/([a-z]{2,20})\/?$/);
  return m ? m[1] : null;
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method !== 'GET' && req.method !== 'POST') return new Response(null, { status: 405 });
  const url = new URL(req.url);
  const gateway = gatewayFromPath(url);
  const adapter = gateway ? adapterFor(gateway, deps.env, deps.fetch) : null;
  if (!gateway || !adapter) return new Response('Unknown gateway.', { status: 404 });
  const params = new URLSearchParams(url.search);
  if (req.method === 'POST' && (req.headers.get('content-type') ?? '').includes('form')) {
    for (const [k, v] of new URLSearchParams((await req.text()).slice(0, 4096))) params.set(k, v);
  }
  const paymentId = adapter.callbackPaymentId(params);
  if (!paymentId) return new Response('No payment.', { status: 400 });
  const ref = `${gateway}:${paymentId}`;
  let found: Lookup | null;
  try {
    found = await rpc<Lookup | null>(deps.env, deps.fetch, 'billing_gateway_lookup', {
      p_ref: ref,
    });
  } catch (e) {
    console.error('billing-webhook lookup', e instanceof Error ? e.message : e);
    return new Response('Try again.', { status: 500 });
  }
  if (!found) return new Response('Unknown payment.', { status: 404 });
  if (found.payment_status === 'succeeded') return back(deps, found.token, 'ok');

  let outcome;
  try {
    outcome = await adapter.confirm(paymentId, params);
  } catch (e) {
    const msg = e instanceof Error ? e.message : String(e);
    console.error('billing-webhook confirm', gateway, msg);
    await rpc(deps.env, deps.fetch, 'billing_gateway_note', {
      p_ref: ref,
      p_kind: 'error',
      p_detail: { message: msg.slice(0, 200), retryable: e instanceof GatewayError && e.retryable },
    }).catch(() => {});
    return back(deps, found.token, 'check');
  }
  let status = outcome.status;
  let reason = outcome.reason ?? null;
  if (status === 'succeeded') {
    if (!sameAmount(outcome.amount, Number(found.total))) {
      status = 'pending';
      reason = `Amount ${outcome.amount} does not match the invoice ${found.total}; check by hand.`;
    } else if (outcome.invoiceNumber && outcome.invoiceNumber !== found.number) {
      status = 'pending';
      reason =
        `Invoice number ${outcome.invoiceNumber} does not match ${found.number}; check by hand.`;
    }
  }
  try {
    await rpc(deps.env, deps.fetch, 'billing_gateway_finish', {
      p_ref: ref,
      p_status: status,
      p_amount: outcome.amount ?? null,
      p_txn: outcome.transactionId ?? null,
      p_reason: reason,
    });
  } catch (e) {
    console.error('billing-webhook finish', e instanceof Error ? e.message : e);
    return back(deps, found.token, 'check');
  }
  return back(
    deps,
    found.token,
    status === 'succeeded' ? 'ok' : status === 'failed' ? 'failed' : 'check',
  );
}
