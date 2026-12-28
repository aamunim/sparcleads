// The public "verify document" page /v/<token> (spec §3.16, decisions D157): institution, document type
// and number, date, status and the holder's name initial only.

export type VerifiedDocument = {
  institution: string;
  institution_bn?: string | null;
  doc_type: string;
  number: string;
  issued_at: string;
  status: "valid" | "void";
  initial?: string | null;
};

export const VERIFY_TOKEN = /^[A-Za-z0-9_-]{32,64}$/;

const TYPES: Record<string, [string, string]> = {
  receipt: ["Money receipt", "মানি রসিদ"],
  refund_receipt: ["Refund receipt", "টাকা ফেরতের রসিদ"],
  offer_letter: ["Offer letter", "ভর্তির প্রস্তাবপত্র"],
  admission_confirmation: ["Admission confirmation", "ভর্তি নিশ্চিতকরণ"],
  admit_card: ["Admit card", "প্রবেশপত্র"],
  waitlist_letter: ["Waitlist letter", "অপেক্ষমাণ তালিকার চিঠি"],
  seat_offer_letter: ["Seat offer letter", "আসন প্রস্তাবপত্র"],
};

export function docTypeName(t: string): [string, string] {
  return TYPES[t] ?? ["Document", "নথি"];
}

const DATE = new Intl.DateTimeFormat("en-GB", {
  timeZone: "Asia/Dhaka",
  day: "numeric",
  month: "short",
  year: "numeric",
});

export function issuedDate(iso: string): string {
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? "" : DATE.format(d);
}

// Best effort per server instance: at most `limit` lookups per minute per address. A whole campus, or a mobile
// operator's customers, share one address, and the tokens are far too long to guess: 30 was too few (D396).
const hits = new Map<string, number[]>();
export function allowLookup(ip: string, now = Date.now(), limit = 150): boolean {
  const recent = (hits.get(ip) ?? []).filter((t) => now - t < 60_000);
  if (recent.length >= limit) {
    hits.set(ip, recent);
    return false;
  }
  recent.push(now);
  hits.set(ip, recent);
  if (hits.size > 10_000) hits.clear();
  return true;
}

// Calls the public RPC with the anon key, cached for a minute. Null: unknown token or Supabase not reachable.
export async function fetchVerified(
  token: string,
  fetcher: typeof fetch = fetch,
): Promise<VerifiedDocument | null> {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key || !VERIFY_TOKEN.test(token)) return null;
  try {
    const res = await fetcher(`${url}/rest/v1/rpc/verify_document`, {
      method: "POST",
      headers: {
        apikey: key,
        authorization: `Bearer ${key}`,
        "content-type": "application/json",
      },
      body: JSON.stringify({ p_token: token }),
      next: { revalidate: 60 },
    } as RequestInit);
    if (!res.ok) return null;
    return (await res.json()) as VerifiedDocument | null;
  } catch {
    return null;
  }
}
