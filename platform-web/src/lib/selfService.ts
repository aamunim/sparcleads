// The applicant self-service page /a/<token> (spec §6.4, decisions D202). No login: the token in
// the link opens the status; a 6-digit SMS code unlocks this browser for 24 hours (HttpOnly cookie).

import { rpcHeaders, rpcUrl } from './publicForm';

export type SelfStep = { name: string; name_bn?: string | null; state: 'done' | 'current' | 'todo' };
export type SelfPaper = { name: string; name_bn?: string | null; state: 'received' | 'not_needed' | 'missing' | 'optional' };

export type SelfInfo = {
  active: boolean;
  unlocked?: boolean;
  need_code?: boolean;
  institution?: string;
  short_name?: string | null;
  phone?: string | null;
  address?: string | null;
  first_name?: string;
  counsellor?: string | null;
  expires_at?: string;
  targets?: { key: string; masked: string }[];
  course?: { name: string; name_bn?: string | null } | null;
  year?: string | null;
  admitted?: boolean;
  student_ref?: string | null;
  steps?: SelfStep[];
  papers_missing?: number;
  papers?: SelfPaper[];
  payment?: { head: string; amount: number; expires_at: string; token?: string | null } | null;
  offer?: { result: 'selected' | 'waitlist'; confirm_by?: string | null } | null;
};

export const SELF_TOKEN = /^[A-Za-z0-9_-]{32,64}$/;

/** The session cookie is bound to the link by its path. */
export function sessionCookie(token: string): { name: string; path: string } {
  return { name: 'ss', path: `/a/${token}` };
}

export async function fetchSelf(
  token: string,
  session: string | null,
  userAgent: string | null,
  fetcher: typeof fetch = fetch,
): Promise<SelfInfo | null> {
  const url = rpcUrl('self_info');
  if (!url || !process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY) return null;
  if (!SELF_TOKEN.test(token)) return { active: false };
  try {
    const res = await fetcher(url, {
      method: 'POST',
      headers: rpcHeaders(),
      body: JSON.stringify({ p_token: token, p_session: session, p_user_agent: userAgent?.slice(0, 300) ?? null }),
      cache: 'no-store',
    });
    if (!res.ok) return null;
    return (await res.json()) as SelfInfo;
  } catch {
    return null;
  }
}

export function stepMark(s: SelfStep['state']): string {
  return s === 'done' ? '✓' : s === 'current' ? '⏳' : '○';
}

export function paperState(s: SelfPaper['state']): string {
  switch (s) {
    case 'received':
      return 'জমা হয়েছে ✓';
    case 'not_needed':
      return 'লাগবে না';
    case 'optional':
      return 'ঐচ্ছিক';
    default:
      return 'জমা হয়নি';
  }
}

const CODE_ERRORS: Record<string, string> = {
  inactive: 'এই লিংকটি আর চালু নেই। ভর্তি অফিস থেকে নতুন লিংক নিন।',
  locked: 'অনেকবার ভুল কোড দেওয়া হয়েছে। ৩০ মিনিট পর আবার চেষ্টা করুন।',
  no_phone: 'এই নম্বরে কোড পাঠানো যাচ্ছে না।',
  too_many: 'অনেকবার কোড চাওয়া হয়েছে। কিছুক্ষণ পর আবার চেষ্টা করুন।',
  call_office: 'এখন কোড পাঠানো যাচ্ছে না। অনুগ্রহ করে অফিসে কল করুন।',
  wrong: 'কোডটি মেলেনি। আবার চেষ্টা করুন।',
  expired: 'কোডের মেয়াদ শেষ। নতুন কোড চান।',
  network: 'সংযোগ করা যায়নি। ইন্টারনেট দেখে আবার চেষ্টা করুন।',
};

export function codeError(e: string | null | undefined): string {
  return CODE_ERRORS[e ?? ''] ?? CODE_ERRORS.network;
}

const DHAKA_DAY = new Intl.DateTimeFormat('bn-BD', { timeZone: 'Asia/Dhaka', day: 'numeric', month: 'long' });

export function dhakaDay(iso: string | null | undefined): string | null {
  if (!iso) return null;
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? null : DHAKA_DAY.format(d);
}

/** What is still to do, in order (spec §6.4.4 "To do" cards that this build has). */
export function todo(info: SelfInfo): string[] {
  const out: string[] = [];
  if (info.admitted) return out;
  if (info.offer?.result === 'selected') {
    const by = dhakaDay(info.offer.confirm_by);
    out.push(by ? `${by}-এর মধ্যে ভর্তি নিশ্চিত করুন` : 'ভর্তি নিশ্চিত করুন');
  }
  if (info.payment) out.push(`${info.payment.head} পরিশোধ করুন`);
  if ((info.papers_missing ?? 0) > 0) out.push(`${info.papers_missing}টি কাগজ জমা দিন`);
  return out;
}
