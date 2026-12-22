// Payment gateway adapters for the platform's own billing (spec §8.5.8, D221). An adapter starts a
// payment for an invoice and later tells us, by asking the gateway itself, whether it went through.
// Callbacks are never trusted on their own: the result always comes from a server-to-server call
// made with our credentials. Credentials are platform secrets (Supabase function secrets) and
// never live in the repository, the database or the browser.

export type GatewayEnv = Record<string, string | undefined>;

export type StartInput = {
  /** Invoice number, e.g. INV-2026-00012; sent as the merchant's invoice number. */
  invoiceNumber: string;
  /** Amount in taka, the invoice total. */
  amount: number;
  /** Where the gateway sends the payer back to (our billing-webhook/<gateway>). */
  callbackUrl: string;
};

export type Started = {
  /** The gateway's id for this payment; stored as `<gateway>:<id>` in billing_payments.gateway_ref. */
  paymentId: string;
  /** Where to send the payer. */
  redirectUrl: string;
};

export type Outcome = {
  status: 'succeeded' | 'failed' | 'pending';
  /** The gateway's transaction id when it succeeded. */
  transactionId?: string;
  amount?: number;
  invoiceNumber?: string;
  reason?: string;
};

export type RefundInput = {
  /** The gateway's id of the payment, and its transaction id. */
  paymentId: string;
  transactionId: string;
  amount: number;
  reason: string;
  invoiceNumber: string;
};

export interface GatewayAdapter {
  readonly name: string;
  /** billing_payments.method for this gateway. */
  readonly method: 'bkash' | 'nagad' | 'card';
  start(input: StartInput): Promise<Started>;
  /** The payment id in the payer's return to our callback, or null when it isn't there. */
  callbackPaymentId(params: URLSearchParams): string | null;
  /**
   * The payer came back. `params` are the callback's query parameters; the adapter confirms with
   * the gateway (execute or query) and never takes the callback's word for it.
   */
  confirm(paymentId: string, params: URLSearchParams): Promise<Outcome>;
  /**
   * Gives money back and returns the gateway's reference. Throws a GatewayError: not retryable means the
   * gateway clearly said no, retryable means we do not know. Missing when the gateway has no such call.
   */
  refund?(input: RefundInput): Promise<string>;
}

export class GatewayError extends Error {
  constructor(message: string, readonly retryable = false) {
    super(message);
  }
}

export type AdapterFactory = (env: GatewayEnv, fetcher: typeof fetch) => GatewayAdapter | null;

/** Reads the payment id out of a callback; needs no keys. */
export type IdReader = (params: URLSearchParams) => string | null;

const factories = new Map<string, AdapterFactory>();
const readers = new Map<string, IdReader>();

export function registerGateway(name: string, factory: AdapterFactory, reader: IdReader): void {
  factories.set(name, factory);
  readers.set(name, reader);
}

/** For a callback that comes before we know whose keys to use; null for an unknown gateway. */
export function idReader(name: string): IdReader | null {
  return readers.get(name) ?? null;
}

/** The adapter for a gateway name, or null when unknown or its secrets are not set. */
export function adapterFor(
  name: string,
  env: GatewayEnv,
  fetcher: typeof fetch,
): GatewayAdapter | null {
  const f = factories.get(name.toLowerCase());
  return f ? f(env, fetcher) : null;
}

export function knownGateways(): string[] {
  return [...factories.keys()];
}

/** Two amounts in taka are the same to the paisa. */
export function sameAmount(a: number | undefined, b: number): boolean {
  return a !== undefined && Number.isFinite(a) && Math.round(a * 100) === Math.round(b * 100);
}
