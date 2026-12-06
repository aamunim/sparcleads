// The public billing page /billing/<token> (spec §8.5, decisions D215): an institution's invoice, how to pay it online
// (only gateways the platform has turned on) and bank transfer details with the invoice number as the reference.

import { VERIFY_TOKEN } from "./verifyDocument";

export type InvoiceLine = { text: string; amount: number };

export type BillingInvoice = {
  number: string;
  institution: string;
  plan?: string | null;
  period: "monthly" | "yearly";
  period_start?: string | null;
  period_end?: string | null;
  lines: InvoiceLine[];
  subtotal: number;
  discount: number;
  vat_rate: number;
  vat_amount: number;
  total: number;
  status: "open" | "paid";
  due_at?: string | null;
  paid_at?: string | null;
  seller?: Record<string, string> | null;
  buyer?: Record<string, string> | null;
  gateways: unknown[];
  bank?: string | null;
  pending: boolean;
  slips?: number;
  vat_text?: string | null;
};

/** Gateway names the platform turned on; anything not a short name is ignored. */
export function gatewayNames(g: unknown[]): string[] {
  return g
    .map((x) =>
      typeof x === "string"
        ? x
        : x &&
            typeof x === "object" &&
            typeof (x as { name?: unknown }).name === "string"
          ? (x as { name: string }).name
          : "",
    )
    .filter((x) => /^[A-Za-z0-9 ._-]{2,30}$/.test(x));
}

/** A day in Dhaka time, like 6 Dec 2026. */
export function dhakaDay(iso?: string | null): string {
  if (!iso) return "";
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "";
  return d.toLocaleDateString("en-GB", {
    day: "numeric",
    month: "short",
    year: "numeric",
    timeZone: "Asia/Dhaka",
  });
}

// Not cached: the state changes when the payment comes in. Null: unknown token or Supabase not reachable.
export async function fetchBillingInvoice(
  token: string,
  fetcher: typeof fetch = fetch,
): Promise<BillingInvoice | null> {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key || !VERIFY_TOKEN.test(token)) return null;
  try {
    const res = await fetcher(`${url}/rest/v1/rpc/billing_page`, {
      method: "POST",
      headers: {
        apikey: key,
        authorization: `Bearer ${key}`,
        "content-type": "application/json",
      },
      body: JSON.stringify({ p_token: token }),
      cache: "no-store",
    });
    if (!res.ok) return null;
    return (await res.json()) as BillingInvoice | null;
  } catch {
    return null;
  }
}

/** Where a deposit slip goes: billing-slips/<token>/slip-<time>.<ext>; null for a file the page won't take. */
export const SLIP_TYPES: Record<string, string> = {
  "image/png": "png",
  "image/jpeg": "jpg",
  "image/webp": "webp",
  "application/pdf": "pdf",
};
export const SLIP_MAX_BYTES = 5 * 1024 * 1024;
export function slipPath(
  token: string,
  type: string,
  size: number,
  now = Date.now(),
): string | null {
  const ext = SLIP_TYPES[type];
  if (!ext || size <= 0 || size > SLIP_MAX_BYTES) return null;
  return `${token}/slip-${now}.${ext}`;
}
