// billing-worker: woken by private.billing_worker_kick() (pg_net, cron `billing-worker` and right after a
// refund is asked). It answers at once and works in the background (D324):
//  - refunds staff asked for go to the gateway, each exactly once: of our own bills with our keys, of
//    applicants' fees with the institution's keys (D335);
//  - pending payments whose payer never came back are asked about again. Only a success is acted on:
//    a "failed" here is someone who closed the page, and telling the owner a day later helps nobody.

import {
  adapterFor,
  type GatewayAdapter,
  type GatewayEnv,
  GatewayError,
  sameAmount,
} from '../_shared/billing/gateway.ts';
import '../_shared/billing/all.ts';
import { feeAdapter } from '../_shared/billing/fees.ts';
import { type DbEnv, rpc } from '../_shared/billing/db.ts';

export type Deps = {
  env: DbEnv & GatewayEnv & { PUSH_SEND_SECRET?: string };
  fetch: typeof fetch;
  /** Keeps background work alive after the answer (EdgeRuntime.waitUntil on Supabase). */
  defer: (work: Promise<unknown>) => void;
};

type Refund = {
  id: string;
  gateway: string;
  payment_id: string;
  txn: string;
  amount: number;
  reason: string;
  number: string;
  /** Set for an applicant's payment: the institution's own account (D335). */
  live?: boolean;
  keys?: Record<string, unknown> | null;
};
type Pending = { scope: 'bill' | 'fee'; ref: string; gateway: string };
type Bill = { number: string; total: number; payment_status: string };
type Fee = {
  number: string;
  amount: number;
  status: string;
  live: boolean;
  keys: Record<string, unknown> | null;
};

const say = (e: unknown) => (e instanceof Error ? e.message : String(e)).slice(0, 200);

export async function runRefund(
  deps: Deps,
  r: Refund,
  scope: 'bill' | 'fee' = 'bill',
): Promise<void> {
  const done = (status: string, reference: string | null, note: string | null) =>
    rpc(deps.env, deps.fetch, scope === 'bill' ? 'gateway_refund_done' : 'fee_refund_done', {
      p_id: r.id,
      p_status: status,
      p_reference: reference,
      p_note: note,
    });
  // the institution's keys or ours, never one in place of the other
  const adapter = scope === 'bill'
    ? adapterFor(r.gateway, deps.env, deps.fetch)
    : r.live && r.keys
    ? feeAdapter(r.gateway, true, r.keys, deps.fetch)
    : null;
  if (!adapter?.refund) {
    await done('failed', null, 'This gateway is not set up for refunds.');
    return;
  }
  let reference: string;
  try {
    reference = await adapter.refund({
      paymentId: r.payment_id,
      transactionId: r.txn,
      amount: Number(r.amount),
      reason: r.reason,
      invoiceNumber: r.number,
    });
  } catch (e) {
    // a clear no can be tried again by staff; anything else may have gone, so a person has to look
    const no = e instanceof GatewayError && !e.retryable;
    console.error('billing-worker refund', r.gateway, say(e));
    await done(no ? 'failed' : 'unknown', null, say(e));
    return;
  }
  await done('done', reference, null);
}

export async function runPending(deps: Deps, p: Pending): Promise<boolean> {
  let adapter: GatewayAdapter | null;
  let number: string;
  let amount: number;
  if (p.scope === 'bill') {
    const b = await rpc<Bill | null>(deps.env, deps.fetch, 'billing_gateway_lookup', {
      p_ref: p.ref,
    });
    if (!b || b.payment_status !== 'pending') return false;
    adapter = adapterFor(p.gateway, deps.env, deps.fetch);
    number = b.number;
    amount = Number(b.total);
  } else {
    const f = await rpc<Fee | null>(deps.env, deps.fetch, 'fee_pay_lookup', { p_ref: p.ref });
    if (!f || f.status !== 'pending') return false;
    adapter = feeAdapter(p.gateway, f.live, f.keys, deps.fetch);
    number = f.number;
    amount = Number(f.amount);
  }
  if (!adapter) return false;
  const o = await adapter.confirm(p.ref.slice(p.gateway.length + 1), new URLSearchParams());
  if (o.status !== 'succeeded' || o.amount === undefined || !o.transactionId) return false;
  let status = 'succeeded';
  let reason: string | null = null;
  if (o.invoiceNumber && o.invoiceNumber !== number) {
    status = 'pending';
    reason = `Number ${o.invoiceNumber} does not match ${number}; check by hand.`;
  } else if (p.scope === 'bill' && !sameAmount(o.amount, amount)) {
    status = 'pending';
    reason = `Amount ${o.amount} does not match the invoice ${amount}; check by hand.`;
  }
  // for applicants' fees the database itself keeps another amount for the admins and makes no receipt
  await rpc(
    deps.env,
    deps.fetch,
    p.scope === 'bill' ? 'billing_gateway_finish' : 'fee_pay_finish',
    {
      p_ref: p.ref,
      p_status: status,
      p_amount: o.amount,
      p_txn: o.transactionId,
      p_reason: reason,
    },
  );
  return status === 'succeeded';
}

export async function work(deps: Deps): Promise<void> {
  for (const scope of ['bill', 'fee'] as const) {
    try {
      const refunds = await rpc<Refund[]>(
        deps.env,
        deps.fetch,
        scope === 'bill' ? 'gateway_refund_claim' : 'fee_refund_claim',
        { p_limit: 5 },
      );
      for (const r of refunds) {
        await runRefund(deps, r, scope).catch((e) =>
          console.error('billing-worker refund', say(e))
        );
      }
    } catch (e) {
      console.error('billing-worker refunds', say(e));
    }
  }
  try {
    const list = await rpc<Pending[]>(deps.env, deps.fetch, 'gateway_pending_claim', {
      p_limit: 10,
    });
    await Promise.all(
      list.map((p) =>
        runPending(deps, p).catch((e) => console.error('billing-worker pending', p.gateway, say(e)))
      ),
    );
  } catch (e) {
    console.error('billing-worker pending', say(e));
  }
}

function sameSecret(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

export function handle(req: Request, deps: Deps): Response {
  if (req.method !== 'POST') return new Response(null, { status: 405 });
  const secret = deps.env.PUSH_SEND_SECRET ?? '';
  if (!secret || !sameSecret(req.headers.get('x-worker-secret') ?? '', secret)) {
    return new Response('unauthorized', { status: 401 });
  }
  if (!deps.env.SUPABASE_URL || !deps.env.SUPABASE_SERVICE_ROLE_KEY) {
    return new Response('not configured', { status: 500 });
  }
  deps.defer(work(deps));
  return new Response('working', { status: 202 });
}
