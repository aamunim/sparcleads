// bKash tokenized checkout (spec §8.5.8). Secrets, set by the platform with
// `supabase secrets set` (never in the repository):
//   PLATFORM_BKASH_BASE_URL   e.g. https://tokenized.sandbox.bka.sh/v1.2.0-beta (sandbox) or the live URL
//   PLATFORM_BKASH_APP_KEY, PLATFORM_BKASH_APP_SECRET, PLATFORM_BKASH_USERNAME, PLATFORM_BKASH_PASSWORD
// Flow: grant a token → create the payment (payer goes to bkashURL) → bKash sends the payer back
// to our callback with paymentID and status → we execute the payment ourselves; if execute does not
// give a clear answer we query its status. Only a "Completed" answer from bKash counts as paid.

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

type BkashReply = Record<string, unknown>;

export class BkashAdapter implements GatewayAdapter {
  readonly name = 'bkash';
  readonly method = 'bkash' as const;

  constructor(
    private readonly cfg: {
      base: string;
      appKey: string;
      appSecret: string;
      username: string;
      password: string;
    },
    private readonly fetcher: typeof fetch,
  ) {}

  static fromEnv(env: GatewayEnv, fetcher: typeof fetch): BkashAdapter | null {
    const base = env.PLATFORM_BKASH_BASE_URL?.replace(/\/+$/, '');
    const {
      PLATFORM_BKASH_APP_KEY,
      PLATFORM_BKASH_APP_SECRET,
      PLATFORM_BKASH_USERNAME,
      PLATFORM_BKASH_PASSWORD,
    } = env;
    if (
      !base || !PLATFORM_BKASH_APP_KEY || !PLATFORM_BKASH_APP_SECRET || !PLATFORM_BKASH_USERNAME ||
      !PLATFORM_BKASH_PASSWORD
    ) {
      return null;
    }
    if (!/^https:\/\/[a-z0-9.-]+\.bka\.sh(\/|$)/.test(base)) return null;
    return new BkashAdapter({
      base,
      appKey: PLATFORM_BKASH_APP_KEY,
      appSecret: PLATFORM_BKASH_APP_SECRET,
      username: PLATFORM_BKASH_USERNAME,
      password: PLATFORM_BKASH_PASSWORD,
    }, fetcher);
  }

  private async post(path: string, body: unknown, headers: Record<string, string>) {
    let res: Response;
    try {
      res = await this.fetcher(`${this.cfg.base}${path}`, {
        method: 'POST',
        headers: { 'content-type': 'application/json', accept: 'application/json', ...headers },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(20_000),
      });
    } catch {
      throw new GatewayError('bKash did not answer.', true);
    }
    let json: BkashReply;
    try {
      json = await res.json();
    } catch {
      throw new GatewayError(`bKash answered ${res.status} without JSON.`, res.status >= 500);
    }
    if (!res.ok) throw new GatewayError(`bKash answered ${res.status}.`, res.status >= 500);
    return json;
  }

  private async token(): Promise<string> {
    const r = await this.post('/tokenized/checkout/token/grant', {
      app_key: this.cfg.appKey,
      app_secret: this.cfg.appSecret,
    }, { username: this.cfg.username, password: this.cfg.password });
    if (typeof r.id_token !== 'string' || !r.id_token) {
      throw new GatewayError(String(r.statusMessage ?? r.msg ?? 'bKash refused the token.'));
    }
    return r.id_token;
  }

  private auth(token: string) {
    return { authorization: token, 'x-app-key': this.cfg.appKey };
  }

  async start(input: StartInput): Promise<Started> {
    const token = await this.token();
    const r = await this.post('/tokenized/checkout/create', {
      mode: '0011',
      payerReference: input.invoiceNumber,
      callbackURL: input.callbackUrl,
      amount: input.amount.toFixed(2),
      currency: 'BDT',
      intent: 'sale',
      merchantInvoiceNumber: input.invoiceNumber,
    }, this.auth(token));
    if (
      r.statusCode !== '0000' || typeof r.paymentID !== 'string' || typeof r.bkashURL !== 'string'
    ) {
      throw new GatewayError(String(r.statusMessage ?? 'bKash could not start the payment.'));
    }
    if (!/^https:\/\/([a-z0-9-]+\.)*(bka\.sh|bkash\.com)\//.test(r.bkashURL)) {
      throw new GatewayError('bKash sent an unexpected payment address.');
    }
    return { paymentId: r.paymentID, redirectUrl: r.bkashURL };
  }

  callbackPaymentId(params: URLSearchParams): string | null {
    return readId(params);
  }

  static outcome(r: BkashReply): Outcome {
    const status = String(r.transactionStatus ?? '');
    const amount = r.amount === undefined ? undefined : Number(r.amount);
    const base = {
      amount,
      invoiceNumber: typeof r.merchantInvoiceNumber === 'string'
        ? r.merchantInvoiceNumber
        : undefined,
    };
    if (status === 'Completed' && typeof r.trxID === 'string' && r.trxID) {
      return { ...base, status: 'succeeded', transactionId: r.trxID };
    }
    if (['Initiated', 'Authorized', 'Pending'].includes(status)) {
      return { ...base, status: 'pending', reason: `bKash: ${status}` };
    }
    return {
      ...base,
      status: 'failed',
      reason: String(r.statusMessage ?? r.errorMessage ?? (status || 'Payment failed')).slice(
        0,
        200,
      ),
    };
  }

  async confirm(paymentId: string, params: URLSearchParams): Promise<Outcome> {
    const said = params.get('status');
    if (said === 'cancel') return { status: 'failed', reason: 'Cancelled by the payer.' };
    if (said === 'failure') return { status: 'failed', reason: 'bKash reported a failure.' };
    const token = await this.token();
    let execute: BkashReply | null = null;
    try {
      execute = await this.post(
        '/tokenized/checkout/execute',
        { paymentID: paymentId },
        this.auth(token),
      );
    } catch (e) {
      if (!(e instanceof GatewayError) || !e.retryable) throw e;
    }
    if (execute && execute.transactionStatus) return BkashAdapter.outcome(execute);
    // No clear answer (timeout, already executed, …): ask bKash for the payment's status.
    const status = await this.post(
      '/tokenized/checkout/payment/status',
      { paymentID: paymentId },
      this.auth(token),
    );
    return BkashAdapter.outcome(status);
  }

  async refund(input: RefundInput): Promise<string> {
    let token: string;
    try {
      token = await this.token();
    } catch (e) {
      // nothing was sent yet
      throw new GatewayError(e instanceof Error ? e.message : 'bKash refused the token.');
    }
    const r = await this.post('/tokenized/checkout/payment/refund', {
      paymentID: input.paymentId,
      trxID: input.transactionId,
      amount: input.amount.toFixed(2),
      sku: input.invoiceNumber.slice(0, 50),
      reason: input.reason.slice(0, 100),
    }, this.auth(token));
    if (typeof r.refundTrxID === 'string' && r.refundTrxID && r.transactionStatus === 'Completed') {
      return r.refundTrxID;
    }
    if (r.statusCode !== undefined && r.statusCode !== '0000') {
      throw new GatewayError(String(r.statusMessage ?? `bKash: ${r.statusCode}`).slice(0, 200));
    }
    throw new GatewayError(`bKash: ${String(r.transactionStatus ?? 'no clear answer')}`, true);
  }
}

function readId(params: URLSearchParams): string | null {
  const id = params.get('paymentID');
  return id && /^[A-Za-z0-9_-]{6,80}$/.test(id) ? id : null;
}

registerGateway('bkash', (env, fetcher) => BkashAdapter.fromEnv(env, fetcher), readId);
