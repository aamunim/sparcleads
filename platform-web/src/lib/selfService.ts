// The applicant self-service page /a/<token> (spec §6.4, decisions D202). No login: the token in
// the link opens the status; a 6-digit SMS code unlocks this browser for 24 hours (HttpOnly cookie).

import { say, type PageLang } from './pageLang';
import { customValues, rpcHeaders, rpcUrl, type CustomRaw, type PublicField } from './publicForm';

type Pair = [bn: string, en: string];
export type SelfStep = { name: string; name_bn?: string | null; state: 'done' | 'current' | 'todo' };
export type PaperRule = { accept?: 'image' | 'pdf'; width?: number; height?: number; img_kb?: number; pdf_kb?: number };
export type SelfPaper = {
  name: string;
  name_bn?: string | null;
  about?: string | null;
  state: 'received' | 'not_needed' | 'missing' | 'optional' | 'waiting' | 'rejected';
  /** Present when this browser may send the paper (D316). */
  key?: string | null;
  /** What the institution takes for this paper (D378). */
  rule?: PaperRule | null;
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
  /** An open payment link, or (can_start) the amount due that can be paid from here (D318). */
  payment?: { head: string; amount: number; expires_at?: string | null; token?: string | null; can_start?: boolean } | null;
  offer?: SelfOffer | null;
  /** Admission tests: only in an unlocked browser (D317). */
  tests?: SelfTest[] | null;
  tests_to_book?: number | null;
  /** Receipts, letters and cards to open and print: only in an unlocked browser (D333). */
  documents?: SelfDocumentLine[] | null;
};

export type SelfDocumentLine = { key: string; type: string; number: string; at: string; amount?: number | null };

export type SelfOffer = {
  result: 'selected' | 'waitlist';
  confirm_by?: string | null;
  answer?: 'accepted' | 'declined' | null;
  can_answer?: boolean | null;
  late?: boolean | null;
  /** The offer letter can be opened at /a/<token>/doc/offer (D365). */
  letter?: boolean | null;
  /** The institution's conditions, in the languages it wrote. */
  terms?: { bn?: string; en?: string } | null;
  test?: string | null;
  fee?: number | null;
  discount?: number | null;
};

export type SelfTest = {
  key: string;
  name: string;
  booked?: {
    at: string;
    place?: string | null;
    room?: string | null;
    card: string;
    slot?: string | null;
    can_change?: boolean;
    can_cancel?: boolean;
  } | null;
  slots?: { key: string; at: string; place?: string | null; left: number }[];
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

export function paperState(s: SelfPaper['state'], lang: PageLang = 'bn'): string {
  const w = say(lang);
  switch (s) {
    case 'received':
      return w('জমা হয়েছে ✓', 'Received ✓');
    case 'not_needed':
      return w('লাগবে না', 'Not needed');
    case 'waiting':
      return w('পাঠানো হয়েছে, অফিস দেখছে', 'Sent, the office is checking');
    case 'rejected':
      return w('আবার পাঠাতে হবে', 'Send it again');
    case 'optional':
      return w('ঐচ্ছিক', 'Optional');
    default:
      return w('জমা হয়নি', 'Not received');
  }
}

const CODE_ERRORS: Record<string, Pair> = {
  inactive: ['এই লিংকটি আর চালু নেই। ভর্তি অফিস থেকে নতুন লিংক নিন।', 'This link is no longer active. Ask the admission office for a new one.'],
  locked: ['অনেকবার ভুল কোড দেওয়া হয়েছে। ৩০ মিনিট পর আবার চেষ্টা করুন।', 'Too many wrong codes. Try again in 30 minutes.'],
  no_phone: ['এই নম্বরে কোড পাঠানো যাচ্ছে না।', 'We cannot send a code to this number.'],
  too_many: ['অনেকবার কোড চাওয়া হয়েছে। কিছুক্ষণ পর আবার চেষ্টা করুন।', 'Too many codes were asked for. Try again later.'],
  call_office: ['এখন কোড পাঠানো যাচ্ছে না। অনুগ্রহ করে অফিসে কল করুন।', 'We cannot send a code now. Please call the office.'],
  wrong: ['কোডটি মেলেনি। আবার চেষ্টা করুন।', 'The code does not match. Try again.'],
  expired: ['কোডের মেয়াদ শেষ। নতুন কোড চান।', 'The code is too old. Ask for a new one.'],
  network: ['সংযোগ করা যায়নি। ইন্টারনেট দেখে আবার চেষ্টা করুন।', 'No connection. Check the internet and try again.'],
};

export function codeError(e: string | null | undefined, lang: PageLang = 'bn'): string {
  return say(lang)(...(CODE_ERRORS[e ?? ''] ?? CODE_ERRORS.network));
}

const days = (o: Intl.DateTimeFormatOptions) => ({ bn: new Intl.DateTimeFormat('bn-BD', { timeZone: 'Asia/Dhaka', ...o }), en: new Intl.DateTimeFormat('en-GB', { timeZone: 'Asia/Dhaka', ...o }) });
const DHAKA_DAY = days({ day: 'numeric', month: 'long' });

export function dhakaDay(iso: string | null | undefined, lang: PageLang = 'bn'): string | null {
  if (!iso) return null;
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? null : DHAKA_DAY[lang].format(d);
}

/** The two names the server gives a fee, in Bangla; staff can write any other. */
export function feeHead(head: string, lang: PageLang = 'bn'): string {
  return lang === 'en' ? head : head === 'Form fee' ? 'ফরম ফি' : head === 'Admission fee' ? 'ভর্তি ফি' : head;
}

/** What is still to do, in order (spec §6.4.4 "To do" cards that this build has). */
export function todo(info: SelfInfo, lang: PageLang = 'bn'): string[] {
  const w = say(lang);
  const out: string[] = [];
  if (info.admitted) return out;
  if (info.offer?.result === 'selected' && !info.offer.answer && !info.offer.late) {
    const by = dhakaDay(info.offer.confirm_by, lang);
    out.push(by ? w(`${by}-এর মধ্যে ভর্তির প্রস্তাবের উত্তর দিন`, `Answer the admission offer by ${by}`) : w('ভর্তির প্রস্তাবের উত্তর দিন', 'Answer the admission offer'));
  }
  if (info.form === 'todo') out.push(w('আপনার ফর্ম পূরণ করুন', 'Fill in your form'));
  if (info.form === 'draft') out.push(w('ফর্মটি শেষ করে জমা দিন', 'Finish and send your form'));
  if ((info.tests_to_book ?? 0) > 0) out.push(w('ভর্তি পরীক্ষার সময় বেছে নিন', 'Choose a time for the admission test'));
  if (info.payment) out.push(w(`${feeHead(info.payment.head)} পরিশোধ করুন`, `Pay the ${info.payment.head.toLowerCase()}`));
  if ((info.papers_missing ?? 0) > 0) out.push(w(`${info.papers_missing}টি কাগজ জমা দিন`, `Give ${info.papers_missing} ${info.papers_missing === 1 ? 'paper' : 'papers'}`));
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

export const FORM_LABELS: Record<string, Pair> = {
  name: ['পুরো নাম', 'Full name'],
  alt_phone: ['আরেকটি মোবাইল নম্বর', 'Another mobile number'],
  whatsapp: ['হোয়াটসঅ্যাপ নম্বর', 'WhatsApp number'],
  email: ['ইমেইল', 'Email'],
  area: ['এলাকা / ঠিকানা', 'Area / address'],
  workplace: ['এখনকার শিক্ষাপ্রতিষ্ঠান বা কর্মস্থল', 'Present school, college or workplace'],
  guardian_name: ['অভিভাবকের নাম', 'Guardian\'s name'],
  guardian_relation: ['অভিভাবকের সাথে সম্পর্ক', 'How the guardian is related'],
  guardian_phone: ['অভিভাবকের মোবাইল নম্বর', 'Guardian\'s mobile number'],
};
/** What a built-in field is called; a field this build does not know shows its key. */
export const formLabel = (key: string, lang: PageLang = 'bn'): string => (FORM_LABELS[key] ? say(lang)(...FORM_LABELS[key]) : key);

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

const FORM_ERRORS: Record<string, Pair> = {
  code: ['সময় শেষ হয়ে গেছে। আগের পাতায় গিয়ে আবার কোড দিয়ে খুলুন।', 'The time is over. Go back to the page before and enter a new code.'],
  closed: ['এই ধাপটি এখন বন্ধ আছে।', 'This step is closed now.'],
  locked: ['ফর্মটি জমা হয়ে গেছে। বদলাতে চাইলে অফিসকে বলুন।', 'The form is already sent. To change it, tell the office.'],
  name: ['আপনার পুরো নাম লিখুন।', 'Type your full name.'],
  required: ['তারকা (*) দেওয়া সব ঘর পূরণ করুন।', 'Fill in every box with a star (*).'],
  phone: ['সঠিক মোবাইল নম্বর দিন (01XXXXXXXXX)।', 'Give a right mobile number (01XXXXXXXXX).'],
  email: ['ইমেইল ঠিকানাটি আবার দেখুন।', 'Look at the email address again.'],
  number: ['সংখ্যার ঘরে শুধু সংখ্যা লিখুন।', 'Write only numbers in number boxes.'],
  invalid: ['তথ্যগুলো আবার দেখে পাঠান।', 'Look at the answers again, then send.'],
  network: ['সংযোগ করা যায়নি। ইন্টারনেট দেখে আবার চেষ্টা করুন।', 'No connection. Check the internet and try again.'],
};

export function formError(e: string | null | undefined, lang: PageLang = 'bn'): string {
  return say(lang)(...(FORM_ERRORS[e ?? ''] ?? FORM_ERRORS.network));
}

export const MAX_FILE = 4 * 1024 * 1024;

const FILE_ERRORS: Record<string, Pair> = {
  code: FORM_ERRORS.code,
  closed: FORM_ERRORS.closed,
  type: ['শুধু ছবি (JPG, PNG, WebP) বা PDF পাঠানো যায়।', 'Only photos (JPG, PNG, WebP) or PDF can be sent.'],
  size: ['ফাইলটি বড়। ৪ MB-এর ছোট ফাইল দিন।', 'The file is too big. Give one smaller than 4 MB.'],
  only_image: ['এই কাগজের জন্য শুধু ছবি পাঠানো যায়।', 'Only a photo can be sent for this paper.'],
  only_pdf: ['এই কাগজের জন্য শুধু PDF পাঠানো যায়।', 'Only a PDF can be sent for this paper.'],
  pdf_big: ['PDF-টি এই কাগজের সীমার চেয়ে বড়।', 'The PDF is bigger than this paper allows.'],
  paper: ['এই কাগজটি আর তালিকায় নেই। পাতাটি রিফ্রেশ করুন।', 'This paper is no longer on the list. Refresh the page.'],
  done: ['এই কাগজটি আগেই জমা হয়েছে।', 'This paper is already in.'],
  paper_full: ['একটি কাগজের জন্য একবারে ৩টি ফাইল পাঠানো যায়।', 'Up to 3 files can be sent for one paper.'],
  too_many: ['আজ আর ফাইল পাঠানো যাবে না। কাল আবার চেষ্টা করুন বা অফিসে কথা বলুন।', 'No more files today. Try again tomorrow or talk to the office.'],
  gone: ['অফিস ফাইলটি দেখে ফেলেছে, এখন আর সরানো যাবে না।', 'The office has seen the file, so it cannot be removed.'],
};

export function fileError(e: string | null | undefined, lang: PageLang = 'bn'): string {
  return say(lang)(...(FILE_ERRORS[e ?? ''] ?? FORM_ERRORS.network));
}

/** New width and height so that the longest side is at most [max]; never larger than it was. */
export function fitWithin(w: number, h: number, max = 1600): [number, number] {
  const k = Math.min(1, max / Math.max(w, h));
  return [Math.max(1, Math.round(w * k)), Math.max(1, Math.round(h * k))];
}

/** The size of the finished picture and where the photo goes on it: a fixed size gets white edges, nothing is cut off. */
export function placePicture(w: number, h: number, rule?: PaperRule | null) {
  if (!rule?.width || !rule.height) {
    const [cw, ch] = fitWithin(w, h);
    return { width: cw, height: ch, x: 0, y: 0, w: cw, h: ch };
  }
  const k = Math.min(rule.width / w, rule.height / h);
  const pw = Math.max(1, Math.round(w * k));
  const ph = Math.max(1, Math.round(h * k));
  return { width: rule.width, height: rule.height, x: Math.floor((rule.width - pw) / 2), y: Math.floor((rule.height - ph) / 2), w: pw, h: ph };
}

/** JPEG qualities to try, best first, until the picture is under the paper's limit. */
export const QUALITY_STEPS = [0.9, 0.82, 0.74, 0.66, 0.58, 0.5, 0.42, 0.35];

/** Why a file cannot go up for this paper, before it is sent. */
export function ruleProblem(type: string, size: number, rule?: PaperRule | null): string | undefined {
  const pdf = type === 'application/pdf';
  if (rule?.accept === 'image' && pdf) return 'only_image';
  if (rule?.accept === 'pdf' && !pdf) return 'only_pdf';
  return pdf && rule?.pdf_kb && size > rule.pdf_kb * 1024 ? 'pdf_big' : undefined;
}

export function acceptFor(rule?: PaperRule | null): string {
  const pictures = 'image/jpeg,image/png,image/webp';
  return rule?.accept === 'image' ? pictures : rule?.accept === 'pdf' ? 'application/pdf' : `${pictures},application/pdf`;
}

/** "Only PDF · PDF at most 500 KB"; empty without anything the applicant has to know. */
export function ruleText(rule: PaperRule | null | undefined, lang: PageLang = 'bn'): string {
  const w = say(lang);
  const n = (v: number) => (lang === 'bn' ? bnNumber(v) : String(v));
  return [
    rule?.accept === 'image' && w('শুধু ছবি', 'Only a photo'),
    rule?.accept === 'pdf' && w('শুধু PDF', 'Only a PDF'),
    rule?.pdf_kb && rule.accept !== 'image' && w(`PDF সর্বোচ্চ ${n(rule.pdf_kb)} KB`, `PDF at most ${n(rule.pdf_kb)} KB`),
  ]
    .filter(Boolean)
    .join(' · ');
}

// ---------------------------------------------------------------------------
// The admission test and the offer (§6.4.4 4-5, D317)
// ---------------------------------------------------------------------------

const DHAKA_DATE = days({ weekday: 'long', day: 'numeric', month: 'long' });

export function bnNumber(n: number | string): string {
  return String(n).replace(/\d/g, (d) => '০১২৩৪৫৬৭৮৯'[Number(d)]);
}

/** "শুক্রবার ১৫ জানুয়ারি, সকাল ১০:০০" in Dhaka time. */
export function dhakaTime(iso: string | null | undefined, lang: PageLang = 'bn'): string {
  const d = new Date(iso ?? '');
  if (Number.isNaN(d.getTime())) return '';
  const local = new Date(d.getTime() + 6 * 60 * 60 * 1000);
  const h = local.getUTCHours();
  if (lang === 'en') return `${DHAKA_DATE.en.format(d)}, ${h % 12 || 12}:${String(local.getUTCMinutes()).padStart(2, '0')} ${h < 12 ? 'AM' : 'PM'}`;
  const part = h < 4 ? 'রাত' : h < 6 ? 'ভোর' : h < 12 ? 'সকাল' : h < 15 ? 'দুপুর' : h < 18 ? 'বিকেল' : h < 20 ? 'সন্ধ্যা' : 'রাত';
  return `${DHAKA_DATE.bn.format(d)}, ${part} ${bnNumber(h % 12 || 12)}:${bnNumber(String(local.getUTCMinutes()).padStart(2, '0'))}`;
}

const STEP_ERRORS: Record<string, Pair> = {
  code: FORM_ERRORS.code,
  closed: FORM_ERRORS.closed,
  full: ['এই সময়ের আসন এইমাত্র শেষ হয়ে গেছে। অন্য একটি সময় বেছে নিন।', 'The last seat at this time was just taken. Choose another time.'],
  late: ['এখন আর এখান থেকে করা যাবে না। অনুগ্রহ করে অফিসে যোগাযোগ করুন।', 'This can no longer be done here. Please contact the office.'],
  answered: ['আপনার উত্তর আগেই জমা হয়েছে। বদলাতে চাইলে অফিসকে বলুন।', 'Your answer is already in. To change it, tell the office.'],
  name: ['আপনার পুরো নাম লিখুন।', 'Type your full name.'],
  reason: ['কেন ভর্তি হচ্ছেন না, এক লাইনে লিখুন।', 'Write in one line why you are not joining.'],
};

export function stepError(e: string | null | undefined, lang: PageLang = 'bn'): string {
  return say(lang)(...(STEP_ERRORS[e ?? ''] ?? FORM_ERRORS.network));
}

const icsTime = (d: Date) => d.toISOString().replace(/[-:]|\.\d{3}/g, '');
const icsText = (s: string) => s.replace(/([\\;,])/g, '\\$1').replace(/\r?\n/g, '\\n');

/** A calendar file for the booked test, with a reminder the day before. */
export function testCalendar(test: SelfTest, college: string): string | null {
  const start = new Date(test.booked?.at ?? '');
  if (!test.booked || Number.isNaN(start.getTime())) return null;
  return [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//sparcleads//self-service//BN',
    'BEGIN:VEVENT',
    `UID:${test.key}@sparcleads`,
    `DTSTAMP:${icsTime(start)}`,
    `DTSTART:${icsTime(start)}`,
    `DTEND:${icsTime(new Date(start.getTime() + 60 * 60 * 1000))}`,
    `SUMMARY:${icsText(`${test.name} · ${college}`)}`,
    ...(test.booked.place ? [`LOCATION:${icsText(test.booked.place)}`] : []),
    `DESCRIPTION:${icsText(`Admit card: ${test.booked.card}`)}`,
    'BEGIN:VALARM',
    'ACTION:DISPLAY',
    'DESCRIPTION:Reminder',
    'TRIGGER:-P1D',
    'END:VALARM',
    'END:VEVENT',
    'END:VCALENDAR',
    '',
  ].join('\r\n');
}
