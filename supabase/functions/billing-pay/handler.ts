// billing-pay: the public billing page's "Pay with bKash" button posts here (token, gateway).
// We check the invoice is open and the gateway turned on, start the payment with the gateway,
// record it as pending and send the payer on to the gateway's page (303, or JSON for scripts).

import { adapterFor, type GatewayEnv, GatewayError } from '../_shared/billing/gateway.ts';
import '../_shared/billing/bkash.ts';
import { type DbEnv, DbError, rpc } from '../_shared/billing/db.ts';

export type Deps = { env: DbEnv & GatewayEnv; fetch: typeof fetch };

const TOKEN = /^[A-Za-z0-9_-]{16,128}$/;

type Begin = { number: string; total: number };

function page(status: number, en: string, bn: string): Response {
  const html =
    `<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Payment</title><body style="font-family:system-ui;margin:2rem;max-width:36rem">
<p>${en}</p><p lang="bn">${bn}</p><p><a href="javascript:history.back()">Back</a></p></body>`;
  return new Response(html, {
    status,
    headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store' },
  });
}

async function readForm(req: Request): Promise<Record<string, string>> {
  const text = (await req.text()).slice(0, 2048);
  if ((req.headers.get('content-type') ?? '').includes('json')) {
    try {
      const v = JSON.parse(text);
      return v && typeof v === 'object' ? v : {};
    } catch {
      return {};
    }
  }
  return Object.fromEntries(new URLSearchParams(text).entries());
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method !== 'POST') {
    return page(405, 'Use the button on the invoice page.', 'ইনভয়েস পেজের বোতাম ব্যবহার করুন।');
  }
  const wantsJson = (req.headers.get('accept') ?? '').includes('application/json');
  const form = await readForm(req);
  const token = String(form.token ?? '');
  const gateway = String(form.gateway ?? '').toLowerCase();
  if (!TOKEN.test(token) || !/^[a-z]{2,20}$/.test(gateway)) {
    return page(400, 'This payment link is not valid.', 'এই পেমেন্ট লিংকটি সঠিক নয়।');
  }
  const adapter = adapterFor(gateway, deps.env, deps.fetch);
  if (!adapter) {
    return page(503, 'This payment method is not available yet.', 'এই পেমেন্ট পদ্ধতি এখনও চালু হয়নি।');
  }
  let inv: Begin;
  try {
    inv = await rpc<Begin>(deps.env, deps.fetch, 'billing_gateway_begin', {
      p_token: token,
      p_gateway: gateway,
    });
  } catch (e) {
    if (e instanceof DbError && e.code === 'P0002') {
      return page(
        404,
        'This invoice is paid or no longer open.',
        'এই ইনভয়েসটি পরিশোধিত বা আর খোলা নেই।',
      );
    }
    if (e instanceof DbError && (e.code === '22023' || e.code === '54000')) {
      return page(409, e.message, 'এখন এই পেমেন্ট শুরু করা যাচ্ছে না।');
    }
    console.error('billing-pay begin', e instanceof Error ? e.message : e);
    return page(500, 'Something went wrong. Try again.', 'কিছু একটা সমস্যা হয়েছে। আবার চেষ্টা করুন।');
  }
  try {
    const started = await adapter.start({
      invoiceNumber: inv.number,
      amount: Number(inv.total),
      callbackUrl: `${deps.env.SUPABASE_URL}/functions/v1/billing-webhook/${gateway}`,
    });
    await rpc(deps.env, deps.fetch, 'billing_gateway_started', {
      p_token: token,
      p_gateway: gateway,
      p_ref: `${gateway}:${started.paymentId}`,
      p_amount: Number(inv.total),
    });
    if (wantsJson) return Response.json({ redirect: started.redirectUrl });
    return new Response(null, {
      status: 303,
      headers: { location: started.redirectUrl, 'cache-control': 'no-store' },
    });
  } catch (e) {
    const msg = e instanceof Error ? e.message : String(e);
    console.error('billing-pay start', gateway, msg);
    if (e instanceof GatewayError) {
      return page(
        502,
        `${adapter.name} could not start the payment. Try again in a minute.`,
        'পেমেন্ট শুরু করা যায়নি। এক মিনিট পর আবার চেষ্টা করুন।',
      );
    }
    return page(500, 'Something went wrong. Try again.', 'কিছু একটা সমস্যা হয়েছে। আবার চেষ্টা করুন।');
  }
}
