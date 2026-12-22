// Nagad merchant checkout (spec §8.5.8, D322). Secrets, set by the platform with
// `supabase secrets set` (never in the repository):
//   PLATFORM_NAGAD_BASE_URL      https://sandbox-ssl.mynagad.com/api/dfs (sandbox) or https://api.mynagad.com/api/dfs
//   PLATFORM_NAGAD_MERCHANT_ID, PLATFORM_NAGAD_PUBLIC_KEY (Nagad's key), PLATFORM_NAGAD_PRIVATE_KEY (ours)
// Flow: initialize (we prove who we are) → complete (amount and callback; the payer goes to callBackUrl)
// → Nagad sends the payer back with payment_ref_id → we ask Nagad to verify that payment. What we send
// is encrypted with Nagad's key and signed with ours; only a "Success" from verify counts as paid.

import {
  constants,
  createPrivateKey,
  createPublicKey,
  createSign,
  privateDecrypt,
  publicEncrypt,
} from 'node:crypto';
import { Buffer } from 'node:buffer';
import {
  type GatewayAdapter,
  type GatewayEnv,
  GatewayError,
  type Outcome,
  registerGateway,
  type Started,
  type StartInput,
} from './gateway.ts';

type Reply = Record<string, unknown>;
type Key = ReturnType<typeof createPublicKey>;

/** Nagad hands out keys as bare base64; a pasted PEM works too. */
export function pem(key: string, kind: 'PUBLIC KEY' | 'PRIVATE KEY'): string {
  const body = key.replace(/-----[A-Z ]+-----/g, '').replace(/\s+/g, '');
  return `-----BEGIN ${kind}-----\n${
    body.match(/.{1,64}/g)?.join('\n') ?? ''
  }\n-----END ${kind}-----\n`;
}

/** yyyyMMddHHmmss in Dhaka, which has no summer time. */
export function dhakaStamp(ms: number): string {
  return new Date(ms + 6 * 3600_000).toISOString().replace(/\D/g, '').slice(0, 14);
}

/** Nagad's order ids: letters and digits, at most 20, never used twice. */
export function orderId(invoiceNumber: string): string {
  const tail = crypto.randomUUID().replace(/-/g, '').slice(0, 8).toUpperCase();
  return invoiceNumber.replace(/[^A-Za-z0-9]/g, '').slice(-12) + tail;
}

export class NagadAdapter implements GatewayAdapter {
  readonly name = 'Nagad';
  readonly method = 'nagad' as const;

  constructor(
    private readonly cfg: { base: string; merchantId: string; theirs: Key; ours: Key },
    private readonly fetcher: typeof fetch,
    private readonly now: () => number = Date.now,
  ) {}

  static fromEnv(env: GatewayEnv, fetcher: typeof fetch): NagadAdapter | null {
    const base = env.PLATFORM_NAGAD_BASE_URL?.replace(/\/+$/, '');
    const merchantId = env.PLATFORM_NAGAD_MERCHANT_ID?.trim();
    const { PLATFORM_NAGAD_PUBLIC_KEY: pub, PLATFORM_NAGAD_PRIVATE_KEY: priv } = env;
    if (!base || !merchantId || !/^[A-Za-z0-9_-]{3,40}$/.test(merchantId) || !pub || !priv) {
      return null;
    }
    if (!/^https:\/\/([a-z0-9-]+\.)*mynagad\.com(\/|$)/.test(base)) return null;
    try {
      return new NagadAdapter({
        base,
        merchantId,
        theirs: createPublicKey(pem(pub, 'PUBLIC KEY')),
        ours: createPrivateKey(pem(priv, 'PRIVATE KEY')),
      }, fetcher);
    } catch {
      console.error('Nagad: a key can not be read'); // never the key itself
      return null;
    }
  }

  private seal(data: unknown): { sensitiveData: string; signature: string } {
    const plain = Buffer.from(JSON.stringify(data));
    return {
      sensitiveData: publicEncrypt(
        { key: this.cfg.theirs, padding: constants.RSA_PKCS1_PADDING },
        plain,
      ).toString('base64'),
      signature: createSign('RSA-SHA256').update(plain).sign(this.cfg.ours).toString('base64'),
    };
  }

  private open(sensitive: string): Reply {
    try {
      const plain = privateDecrypt(
        { key: this.cfg.ours, padding: constants.RSA_PKCS1_PADDING },
        Buffer.from(sensitive, 'base64'),
      );
      return JSON.parse(plain.toString());
    } catch {
      throw new GatewayError("Nagad's answer could not be read. Check the private key.");
    }
  }

  private async call(path: string, body?: unknown): Promise<Reply> {
    let res: Response;
    try {
      res = await this.fetcher(`${this.cfg.base}${path}`, {
        method: body === undefined ? 'GET' : 'POST',
        headers: {
          'content-type': 'application/json',
          accept: 'application/json',
          'x-km-api-version': 'v-0.2.0',
          'x-km-ip-v4': '127.0.0.1',
          'x-km-client-type': 'PC_WEB',
        },
        body: body === undefined ? undefined : JSON.stringify(body),
        signal: AbortSignal.timeout(20_000),
      });
    } catch {
      throw new GatewayError('Nagad did not answer.', true);
    }
    let json: Reply;
    try {
      json = await res.json();
    } catch {
      throw new GatewayError(`Nagad answered ${res.status} without JSON.`, res.status >= 500);
    }
    if (!res.ok) {
      throw new GatewayError(
        `Nagad: ${String(json.message ?? json.reason ?? res.status).slice(0, 150)}`,
        res.status >= 500,
      );
    }
    return json;
  }

  async start(input: StartInput): Promise<Started> {
    const order = orderId(input.invoiceNumber);
    const datetime = dhakaStamp(this.now());
    const id = encodeURIComponent(this.cfg.merchantId);
    const first = await this.call(`/check-out/initialize/${id}/${order}`, {
      dateTime: datetime,
      ...this.seal({
        merchantId: this.cfg.merchantId,
        datetime,
        orderId: order,
        challenge: crypto.randomUUID().replace(/-/g, ''),
      }),
    });
    if (typeof first.sensitiveData !== 'string') {
      throw new GatewayError(
        String(first.message ?? 'Nagad could not start the payment.').slice(0, 200),
      );
    }
    const { paymentReferenceId: ref, challenge } = this.open(first.sensitiveData);
    if (typeof ref !== 'string' || !REF.test(ref) || typeof challenge !== 'string') {
      throw new GatewayError('Nagad gave no payment number.');
    }
    const second = await this.call(`/check-out/complete/${encodeURIComponent(ref)}`, {
      ...this.seal({
        merchantId: this.cfg.merchantId,
        orderId: order,
        currencyCode: '050',
        amount: input.amount.toFixed(2),
        challenge,
      }),
      merchantCallbackURL: input.callbackUrl,
    });
    if (typeof second.callBackUrl !== 'string') {
      throw new GatewayError(
        String(second.message ?? 'Nagad could not start the payment.').slice(0, 200),
      );
    }
    if (!/^https:\/\/([a-z0-9-]+\.)*mynagad\.com(:\d+)?\//.test(second.callBackUrl)) {
      throw new GatewayError('Nagad sent an unexpected payment address.');
    }
    return { paymentId: ref, redirectUrl: second.callBackUrl };
  }

  callbackPaymentId(params: URLSearchParams): string | null {
    return readId(params);
  }

  async confirm(paymentId: string, _params: URLSearchParams): Promise<Outcome> {
    const r = await this.call(`/verify/payment/${encodeURIComponent(paymentId)}`);
    const status = String(r.status ?? '');
    const amount = r.amount === undefined || r.amount === null ? undefined : Number(r.amount);
    if (status === 'Success') {
      if (r.merchantId !== undefined && String(r.merchantId) !== this.cfg.merchantId) {
        return {
          status: 'pending',
          amount,
          reason: 'Nagad named another merchant; check by hand.',
        };
      }
      const txn = r.issuerPaymentRefNo;
      return {
        status: 'succeeded',
        amount,
        transactionId: typeof txn === 'string' && txn ? txn : paymentId.slice(0, 100),
      };
    }
    if (['Aborted', 'Cancelled', 'Failed', 'Fraud', 'InvalidRequest'].includes(status)) {
      return { status: 'failed', amount, reason: `Nagad: ${status}` };
    }
    // Ready, InProgress, OtpSent, OtpVerified, PinGiven, UnKnown … : not finished
    return { status: 'pending', amount, reason: `Nagad: ${status || 'no status'}`.slice(0, 200) };
  }
}

const REF = /^[A-Za-z0-9+/=_-]{6,180}$/;

function readId(params: URLSearchParams): string | null {
  // the number is base64, so a "+" that was not escaped arrives as a space
  const id = params.get('payment_ref_id')?.replace(/ /g, '+');
  return id && REF.test(id) ? id : null;
}

registerGateway('nagad', (env, fetcher) => NagadAdapter.fromEnv(env, fetcher), readId);
