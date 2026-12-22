// The applicant self-service page /a/<token> (spec §6.4, decisions D202). No login: the token in
// the link opens the status; a 6-digit SMS code unlocks this browser for 24 hours (HttpOnly cookie).

import { customValues, rpcHeaders, rpcUrl, type CustomRaw, type PublicField } from './publicForm';

export type SelfStep = { name: string; name_bn?: string | null; state: 'done' | 'current' | 'todo' };
export type SelfPaper = {
  name: string;
  name_bn?: string | null;
  about?: string | null;
  state: 'received' | 'not_needed' | 'missing' | 'optional' | 'waiting' | 'rejected';
  /** Present when this browser may send the paper (D316). */
  key?: string | null;
  /** Why the office sent it back. */
  reason?: string | null;
  /** Files sent and not checked yet. */
  files?: { key: string; name: string }[] | null;
};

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
  form?: 'todo' | 'draft' | 'submitted' | null;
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
    case 'waiting':
      return 'পাঠানো হয়েছে, অফিস দেখছে';
    case 'rejected':
      return 'আবার পাঠাতে হবে';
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
  if (info.form === 'todo') out.push('আপনার ফর্ম পূরণ করুন');
  if (info.form === 'draft') out.push('ফর্মটি শেষ করে জমা দিন');
  if (info.payment) out.push(`${info.payment.head} পরিশোধ করুন`);
  if ((info.papers_missing ?? 0) > 0) out.push(`${info.papers_missing}টি কাগজ জমা দিন`);
  return out;
}

// ---------------------------------------------------------------------------
// The form and the papers (§6.4.4 2-3, D316)
// ---------------------------------------------------------------------------

export type SelfForm = {
  ok: boolean;
  error?: string;
  submitted?: boolean;
  saved_at?: string | null;
  fields?: { key: string; required: boolean }[];
  custom_fields?: PublicField[];
  values?: Record<string, string>;
  custom?: Record<string, unknown>;
};

export const FORM_LABELS: Record<string, string> = {
  name: 'পুরো নাম',
  alt_phone: 'আরেকটি মোবাইল নম্বর',
  whatsapp: 'হোয়াটসঅ্যাপ নম্বর',
  email: 'ইমেইল',
  area: 'এলাকা / ঠিকানা',
  workplace: 'এখনকার শিক্ষাপ্রতিষ্ঠান বা কর্মস্থল',
  guardian_name: 'অভিভাবকের নাম',
  guardian_relation: 'অভিভাবকের সাথে সম্পর্ক',
  guardian_phone: 'অভিভাবকের মোবাইল নম্বর',
};

/** What the server keeps, as the page's inputs hold it: numbers become text. */
export function rawValues(custom: Record<string, unknown> | undefined): CustomRaw {
  const out: CustomRaw = {};
  for (const [k, v] of Object.entries(custom ?? {})) {
    if (typeof v === 'number') out[k] = String(v);
    else if (typeof v === 'string' || typeof v === 'boolean') out[k] = v;
    else if (Array.isArray(v)) out[k] = v.map(String);
  }
  return out;
}

/** The answers to send. A draft may hold a half-typed number, so there it goes as it is. */
export function formPayload(
  values: Record<string, string>,
  fields: PublicField[],
  raw: CustomRaw,
  submit: boolean,
): Record<string, unknown> | null {
  const custom = customValues(fields, raw);
  if (custom === null && submit) return null;
  return { ...values, custom: custom ?? raw };
}

const FORM_ERRORS: Record<string, string> = {
  code: 'সময় শেষ হয়ে গেছে। আগের পাতায় গিয়ে আবার কোড দিয়ে খুলুন।',
  closed: 'এই ধাপটি এখন বন্ধ আছে।',
  locked: 'ফর্মটি জমা হয়ে গেছে। বদলাতে চাইলে অফিসকে বলুন।',
  name: 'আপনার পুরো নাম লিখুন।',
  required: 'তারকা (*) দেওয়া সব ঘর পূরণ করুন।',
  phone: 'সঠিক মোবাইল নম্বর দিন (01XXXXXXXXX)।',
  email: 'ইমেইল ঠিকানাটি আবার দেখুন।',
  number: 'সংখ্যার ঘরে শুধু সংখ্যা লিখুন।',
  invalid: 'তথ্যগুলো আবার দেখে পাঠান।',
  network: 'সংযোগ করা যায়নি। ইন্টারনেট দেখে আবার চেষ্টা করুন।',
};

export function formError(e: string | null | undefined): string {
  return FORM_ERRORS[e ?? ''] ?? FORM_ERRORS.network;
}

export const MAX_FILE = 4 * 1024 * 1024;

const FILE_ERRORS: Record<string, string> = {
  code: FORM_ERRORS.code,
  closed: FORM_ERRORS.closed,
  type: 'শুধু ছবি (JPG, PNG, WebP) বা PDF পাঠানো যায়।',
  size: 'ফাইলটি বড়। ৪ MB-এর ছোট ফাইল দিন।',
  paper: 'এই কাগজটি আর তালিকায় নেই। পাতাটি রিফ্রেশ করুন।',
  done: 'এই কাগজটি আগেই জমা হয়েছে।',
  paper_full: 'একটি কাগজের জন্য একবারে ৩টি ফাইল পাঠানো যায়।',
  too_many: 'আজ আর ফাইল পাঠানো যাবে না। কাল আবার চেষ্টা করুন বা অফিসে কথা বলুন।',
  gone: 'অফিস ফাইলটি দেখে ফেলেছে, এখন আর সরানো যাবে না।',
};

export function fileError(e: string | null | undefined): string {
  return FILE_ERRORS[e ?? ''] ?? FORM_ERRORS.network;
}

/** New width and height so that the longest side is at most [max]; never larger than it was. */
export function fitWithin(w: number, h: number, max = 1600): [number, number] {
  const k = Math.min(1, max / Math.max(w, h));
  return [Math.max(1, Math.round(w * k)), Math.max(1, Math.round(h * k))];
}
