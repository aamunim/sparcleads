// fee-pay: the button on an applicant's pay page (/pay/<token>) posts here. We check the link is open,
// start the payment with the institution's own gateway account, record the try and send the payer on.

import { GatewayError } from '../_shared/billing/gateway.ts';
import { feeAdapter } from '../_shared/billing/fees.ts';
import { type DbEnv, DbError, rpc } from '../_shared/billing/db.ts';

export type Deps = { env: DbEnv; fetch: typeof fetch };

const TOKEN = /^[A-Za-z0-9_-]{20,64}$/;

type Begin = {
  number: string;
  amount: number;
  gateway: string;
  live: boolean;
  keys: Record<string, unknown>;
};

function page(status: number, bn: string, en: string): Response {
  const html =
    `<!doctype html><html lang="bn"><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>পরিশোধ</title><body style="font-family:system-ui;margin:2rem;max-width:36rem">
<p>${bn}</p><p lang="en">${en}</p><p><a href="javascript:history.back()">ফিরে যান</a></p></body></html>`;
  return new Response(html, {
    status,
    headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store' },
  });
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method !== 'POST') {
    return page(405, 'পরিশোধের পাতার বোতাম ব্যবহার করুন।', 'Use the button on the payment page.');
  }
  const token = new URLSearchParams((await req.text()).slice(0, 2048)).get('token') ?? '';
  if (!TOKEN.test(token)) {
    return page(400, 'এই পেমেন্ট লিংকটি সঠিক নয়।', 'This payment link is not valid.');
  }
  let b: Begin;
  try {
    b = await rpc<Begin>(deps.env, deps.fetch, 'fee_pay_begin', { p_token: token });
  } catch (e) {
    const code = e instanceof DbError ? e.code : null;
    if (code === 'P0002') {
      return page(
        404,
        'এই লিংকে আর পরিশোধ করা যাবে না। টাকা দেওয়া হয়ে গেছে, বা লিংকের মেয়াদ শেষ।',
        'This link is paid or no longer open.',
      );
    }
    if (code === '54000') {
      return page(
        429,
        'অনেকবার চেষ্টা হয়েছে। এক ঘণ্টা পর আবার চেষ্টা করুন বা অফিসে পরিশোধ করুন।',
        'Too many tries. Wait an hour or pay at the office.',
      );
    }
    if (code === '22023') {
      return page(
        409,
        'অনলাইনে পরিশোধ এখন বন্ধ আছে। অফিসে পরিশোধ করুন।',
        'Online payment is turned off. Please pay at the office.',
      );
    }
    console.error('fee-pay begin', e instanceof Error ? e.message : e);
    return page(500, 'কিছু একটা সমস্যা হয়েছে। আবার চেষ্টা করুন।', 'Something went wrong. Try again.');
  }
  const adapter = feeAdapter(b.gateway, b.live, b.keys, deps.fetch);
  if (!adapter) {
    console.error('fee-pay: no adapter', b.gateway);
    return page(
      503,
      'অনলাইনে পরিশোধ এখনও চালু হয়নি। অফিসে পরিশোধ করুন।',
      'Online payment is not ready yet. Please pay at the office.',
    );
  }
  try {
    const started = await adapter.start({
      invoiceNumber: b.number,
      amount: Number(b.amount),
      callbackUrl: `${deps.env.SUPABASE_URL}/functions/v1/fee-webhook/${b.gateway}`,
    });
    // recorded before the payer leaves, so that a payment coming back is always known
    await rpc(deps.env, deps.fetch, 'fee_pay_started', {
      p_token: token,
      p_gateway: b.gateway,
      p_live: b.live,
      p_ref: `${b.gateway}:${started.paymentId}`,
      p_amount: Number(b.amount),
    });
    return new Response(null, {
      status: 303,
      headers: { location: started.redirectUrl, 'cache-control': 'no-store' },
    });
  } catch (e) {
    console.error('fee-pay start', b.gateway, e instanceof Error ? e.message : e);
    return page(
      e instanceof GatewayError ? 502 : 500,
      'পরিশোধ শুরু করা যায়নি। এক মিনিট পর আবার চেষ্টা করুন।',
      'The payment could not be started. Try again in a minute.',
    );
  }
}
