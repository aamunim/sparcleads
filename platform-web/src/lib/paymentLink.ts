// The public pay page /pay/<token> (spec §3.18, decisions D160): institution, the name's first letter,
// what it is for, the amount and the link's state. The gateway hand-off comes with the first adapter.

import { VERIFY_TOKEN } from "./verifyDocument";

export type PaymentLink = {
  institution: string;
  initial?: string | null;
  head: string;
  amount: number;
  status: "open" | "paid" | "expired" | "cancelled" | "review";
  expires_at: string;
  gateway?: string | null;
  gateway_ready: boolean;
};

const STATES: Record<PaymentLink["status"], [string, string]> = {
  open: ["Waiting for payment", "পরিশোধের অপেক্ষায়"],
  paid: ["Paid. Thank you.", "পরিশোধ হয়েছে। ধন্যবাদ।"],
  expired: [
    "This link has run out. Ask the office for a new one.",
    "লিংকের মেয়াদ শেষ। অফিস থেকে নতুন লিংক নিন।",
  ],
  cancelled: ["This link was cancelled.", "লিংকটি বাতিল করা হয়েছে।"],
  review: [
    "The payment is being checked by the office.",
    "অফিস পেমেন্টটি যাচাই করছে।",
  ],
};

export function linkState(s: PaymentLink["status"]): [string, string] {
  return STATES[s] ?? STATES.cancelled;
}

const MONEY = new Intl.NumberFormat("en-IN", { maximumFractionDigits: 2 });

export function taka(n: number): string {
  return "৳" + MONEY.format(n);
}

// Not cached: the state changes when the payment comes in. Null: unknown token or Supabase not reachable.
export async function fetchPaymentLink(
  token: string,
  fetcher: typeof fetch = fetch,
): Promise<PaymentLink | null> {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key || !VERIFY_TOKEN.test(token)) return null;
  try {
    const res = await fetcher(`${url}/rest/v1/rpc/payment_link_public`, {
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
    return (await res.json()) as PaymentLink | null;
  } catch {
    return null;
  }
}
