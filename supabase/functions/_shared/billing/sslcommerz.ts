// SSLCommerz hosted checkout: cards, mobile banking and internet banking (spec §8.5.8, D323).
// Secrets, set by the platform with `supabase secrets set` (never in the repository):
//   PLATFORM_SSLCOMMERZ_BASE_URL   https://sandbox.sslcommerz.com or https://securepay.sslcommerz.com
//   PLATFORM_SSLCOMMERZ_STORE_ID, PLATFORM_SSLCOMMERZ_STORE_PASSWORD
// Flow: create a session (the payer goes to GatewayPageURL) → SSLCommerz posts the payer back, and also
// tells us server to server (IPN); both come to the same address → we ask SSLCommerz what happened to our
// transaction number. Only a VALID or VALIDATED answer to that question counts as paid.

import {
  type GatewayAdapter,
  type GatewayEnv,
  GatewayError,
  type Outcome,
  type RefundInput,
  registerGateway,
  type Started,
  type StartInput,
} from './gateway.ts';

type Reply = Record<string, unknown>;

/** Our number for one try: letters and digits, at most 30, never used twice. */
export function transactionId(invoiceNumber: string): string {
  const tail = crypto.randomUUID().replace(/-/g, '').slice(0, 10).toUpperCase();
  return invoiceNumber.replace(/[^A-Za-z0-9]/g, '').slice(-20) + tail;
}

export class SslcommerzAdapter implements GatewayAdapter {
  readonly name = 'SSLCommerz';
  readonly method = 'card' as const;

  constructor(
    private readonly cfg: { base: string; storeId: string; password: string },
    private readonly fetcher: typeof fetch,
  ) {}

  static fromEnv(env: GatewayEnv, fetcher: typeof fetch): SslcommerzAdapter | null {
    const base = env.PLATFORM_SSLCOMMERZ_BASE_URL?.replace(/\/+$/, '');
    const storeId = env.PLATFORM_SSLCOMMERZ_STORE_ID?.trim();
    const password = env.PLATFORM_SSLCOMMERZ_STORE_PASSWORD?.trim();
    if (!base || !storeId || !password) return null;
    if (!/^https:\/\/(sandbox|securepay)\.sslcommerz\.com$/.test(base)) return null;
    return new SslcommerzAdapter({ base, storeId, password }, fetcher);
  }

  private async call(path: string, form?: Record<string, string>): Promise<Reply> {
    let res: Response;
    try {
      res = await this.fetcher(`${this.cfg.base}${path}`, {
        method: form ? 'POST' : 'GET',
        headers: { accept: 'application/json' },
        body: form ? new URLSearchParams(form) : undefined,
        signal: AbortSignal.timeout(20_000),
      });
    } catch {
      // never pass the error on: the address of a query holds the store password
      throw new GatewayError('SSLCommerz did not answer.', true);
    }
    if (!res.ok) throw new GatewayError(`SSLCommerz answered ${res.status}.`, res.status >= 500);
    try {
      return await res.json();
    } catch {
      throw new GatewayError(`SSLCommerz answered ${res.status} without JSON.`);
    }
  }

  async start(input: StartInput): Promise<Started> {
    const id = transactionId(input.invoiceNumber);
    const r = await this.call('/gwprocess/v4/api.php', {
      store_id: this.cfg.storeId,
      store_passwd: this.cfg.password,
      total_amount: input.amount.toFixed(2),
      currency: 'BDT',
      tran_id: id,
      success_url: input.callbackUrl,
      fail_url: input.callbackUrl,
      cancel_url: input.callbackUrl,
      ipn_url: input.callbackUrl,
      shipping_method: 'NO',
      num_of_item: '1',
      product_name: input.invoiceNumber,
      product_category: 'education',
      product_profile: 'non-physical-goods',
      // SSLCommerz insists on these. We do not hand over who the payer is; they type it there if asked.
      cus_name: 'Payer',
      cus_email: 'payer@example.com',
      cus_phone: '01300000000',
      cus_add1: 'Bangladesh',
      cus_city: 'Dhaka',
      cus_country: 'Bangladesh',
    });
    if (r.status !== 'SUCCESS' || typeof r.GatewayPageURL !== 'string') {
      throw new GatewayError(
        String(r.failedreason || 'SSLCommerz could not start the payment.').slice(0, 200),
      );
    }
    if (!/^https:\/\/([a-z0-9-]+\.)*sslcommerz\.com\//.test(r.GatewayPageURL)) {
      throw new GatewayError('SSLCommerz sent an unexpected payment address.');
    }
    return { paymentId: id, redirectUrl: r.GatewayPageURL };
  }

  callbackPaymentId(params: URLSearchParams): string | null {
    return readId(params);
  }

  async confirm(paymentId: string, params: URLSearchParams): Promise<Outcome> {
    const q = new URLSearchParams({
      tran_id: paymentId,
      store_id: this.cfg.storeId,
      store_passwd: this.cfg.password,
      format: 'json',
    });
    const r = await this.call(`/validator/api/merchantTransIDvalidationAPI.php?${q}`);
    if (r.APIConnect !== 'DONE') {
      throw new GatewayError(`SSLCommerz: ${String(r.APIConnect ?? 'no answer').slice(0, 100)}`);
    }
    const list = (Array.isArray(r.element) ? r.element : []) as Reply[];
    const mine = list.filter((e) => e.tran_id === undefined || e.tran_id === paymentId);
    const paid = mine.find((e) => e.status === 'VALID' || e.status === 'VALIDATED');
    if (paid) {
      const amount = paid.amount === undefined ? undefined : Number(paid.amount);
      // a payment SSLCommerz calls risky is held until someone has looked at it
      if (String(paid.risk_level ?? '0') === '1') {
        return { status: 'pending', amount, reason: 'SSLCommerz marks this payment as risky.' };
      }
      if (typeof paid.bank_tran_id !== 'string' || !paid.bank_tran_id) {
        return { status: 'pending', amount, reason: 'SSLCommerz gave no bank number.' };
      }
      return { status: 'succeeded', amount, transactionId: paid.bank_tran_id };
    }
    if (mine.some((e) => e.status === 'PENDING')) {
      return { status: 'pending', reason: 'SSLCommerz: PENDING' };
    }
    const said = String(mine[0]?.status ?? params.get('status') ?? '');
    if (['FAILED', 'CANCELLED', 'UNATTEMPTED', 'EXPIRED'].includes(said)) {
      return { status: 'failed', reason: `SSLCommerz: ${said}` };
    }
    return { status: 'pending', reason: 'SSLCommerz does not know this payment yet.' };
  }

  async refund(input: RefundInput): Promise<string> {
    const q = new URLSearchParams({
      bank_tran_id: input.transactionId,
      refund_amount: input.amount.toFixed(2),
      refund_remarks: input.reason.slice(0, 200),
      refe_id: input.invoiceNumber,
      store_id: this.cfg.storeId,
      store_passwd: this.cfg.password,
      v: '1',
      format: 'json',
    });
    const r = await this.call(`/validator/api/merchantTransIDvalidationAPI.php?${q}`);
    // "processing" means they took it and the bank does the rest
    if (r.APIConnect === 'DONE' && (r.status === 'success' || r.status === 'processing')) {
      return String(r.refund_ref_id || r.bank_tran_id || input.transactionId).slice(0, 100);
    }
    if (
      r.status === 'failed' ||
      ['INVALID_REQUEST', 'FAILED', 'INACTIVE'].includes(String(r.APIConnect))
    ) {
      throw new GatewayError(
        `SSLCommerz: ${String(r.errorReason || r.APIConnect || 'refused').slice(0, 180)}`,
      );
    }
    throw new GatewayError('SSLCommerz gave no clear answer.', true);
  }
}

function readId(params: URLSearchParams): string | null {
  const id = params.get('tran_id');
  return id && /^[A-Za-z0-9]{10,30}$/.test(id) ? id : null;
}

registerGateway('sslcommerz', (env, fetcher) => SslcommerzAdapter.fromEnv(env, fetcher), readId);
