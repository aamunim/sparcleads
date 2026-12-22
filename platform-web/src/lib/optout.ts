// The public opt-out page behind the STOP link (spec §1.25.5 item 3, decisions D294):
// /i/<slug>/stop/<token>. The token stands for one number or email of one institution; the page shows
// it masked and stops promotional messages or every message. Lifting a stop is not offered here.

import { rpcHeaders, rpcUrl } from './publicForm';

export type OptoutInfo = {
  institution: string;
  slug: string;
  kind: 'phone' | 'email';
  masked: string | null;
  status: 'opted_in' | 'opted_out' | 'opted_out_all' | null;
};

/** private.short_token(12): base64 letters with + / = turned into x y z. */
export const STOP_TOKEN = /^[A-Za-z0-9]{12}$/;

/** The page's info; 'unknown' for a token that names nothing, null when Supabase cannot be reached. */
export async function fetchOptout(token: string, fetcher: typeof fetch = fetch): Promise<OptoutInfo | 'unknown' | null> {
  if (!STOP_TOKEN.test(token)) return 'unknown';
  const url = rpcUrl('optout_page');
  if (!url) return null;
  try {
    const res = await fetcher(url, {
      method: 'POST',
      headers: rpcHeaders(),
      body: JSON.stringify({ p_token: token }),
      cache: 'no-store',
    });
    if (!res.ok) return null;
    const out = (await res.json()) as OptoutInfo | null;
    return out ?? 'unknown';
  } catch {
    return null;
  }
}

export type OptoutChoice = { all: boolean; bn: string; en: string };

export type OptoutView = {
  what: string;
  whatEn: string;
  /** Already stopped: 'some' (promotional) or 'all'; null while messages still go. */
  stopped: 'some' | 'all' | null;
  choices: OptoutChoice[];
};

export function optoutView(info: OptoutInfo): OptoutView {
  const email = info.kind === 'email';
  const stopped = info.status === 'opted_out_all' ? 'all' : info.status === 'opted_out' ? 'some' : null;
  const some: OptoutChoice = email
    ? { all: false, bn: 'প্রচারের ইমেইল বন্ধ করুন', en: 'Stop promotional emails' }
    : { all: false, bn: 'প্রচারের SMS বন্ধ করুন', en: 'Stop promotional SMS' };
  const all: OptoutChoice = email
    ? { all: true, bn: 'সব ইমেইল বন্ধ করুন', en: 'Stop every email' }
    : { all: true, bn: 'সব SMS ও WhatsApp বন্ধ করুন', en: 'Stop every SMS and WhatsApp message' };
  return {
    what: email ? 'এই ইমেইলে' : 'এই নম্বরে',
    whatEn: email ? 'this email' : 'this number',
    stopped,
    // a stop-all cannot be narrowed here; after a promotional stop only the wider one is left
    choices: stopped === 'all' ? [] : stopped === 'some' ? [all] : [some, all],
  };
}

export type StopAnswer = { ok: boolean; error?: 'busy' | 'unknown' | 'network' };

export const STOP_ERRORS: Record<NonNullable<StopAnswer['error']>, string> = {
  busy: 'অনেকবার চেষ্টা হয়েছে। এক ঘণ্টা পর আবার চেষ্টা করুন।',
  unknown: 'লিংকটি আর চালু নেই।',
  network: 'ইন্টারনেট সংযোগে সমস্যা। আবার চেষ্টা করুন।',
};

/** Records a stop, with the browser's name only; no IP address is sent or kept (D294). */
export async function submitOptout(
  token: string,
  all: boolean,
  userAgent: string | null,
  fetcher: typeof fetch = fetch,
): Promise<StopAnswer> {
  if (!STOP_TOKEN.test(token)) return { ok: false, error: 'unknown' };
  const url = rpcUrl('optout_page_submit');
  if (!url) return { ok: false, error: 'network' };
  try {
    const res = await fetcher(url, {
      method: 'POST',
      headers: rpcHeaders(),
      body: JSON.stringify({ p_token: token, p_all: all, p_user_agent: userAgent?.slice(0, 120) ?? null }),
      cache: 'no-store',
    });
    if (!res.ok) {
      const body = (await res.json().catch(() => null)) as { code?: string } | null;
      return { ok: false, error: body?.code === '54000' ? 'busy' : 'network' };
    }
    return (await res.json()) === true ? { ok: true } : { ok: false, error: 'unknown' };
  } catch {
    return { ok: false, error: 'network' };
  }
}
