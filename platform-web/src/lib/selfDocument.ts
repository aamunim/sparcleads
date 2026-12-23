// A receipt or letter on the applicant's page /a/<token>/doc/<key> (spec §6.4.4 7, D333): the same layout, values and
// words as the app's PDF (Documents.kt and DocumentPdf.kt), drawn as a page to print or save as PDF.

import { rpcHeaders, rpcUrl } from './publicForm';
import { SELF_TOKEN } from './selfService';

export type DocBlock = {
  type: string;
  text?: string | null;
  table?: string | null;
  align?: string | null;
  size?: string | null;
  bold?: boolean | null;
};
type Money = number | string | null | undefined;
export type SelfDocument = {
  doc_type: string;
  number: string;
  status: 'valid' | 'void';
  issued_at: string;
  verify_token: string;
  template: { page?: string; copies?: number; language?: string; blocks: DocBlock[] };
  values: Record<string, unknown>;
  tables: {
    payments?: { receipt_no?: string; kind?: string; amount?: Money; method?: string }[];
    fees?: { name?: string; amount?: Money }[];
    totals?: Record<string, Money>;
  };
};

/** "offer" is the offer letter, made when a selected applicant opens it (D365). */
export const DOC_KEY = /^([0-9a-f]{20}|offer)$/;

/** Null: not there, or this browser is not unlocked. undefined: no connection. */
export async function fetchSelfDocument(
  token: string,
  session: string | null,
  key: string,
  fetcher: typeof fetch = fetch,
): Promise<SelfDocument | null | undefined> {
  if (!SELF_TOKEN.test(token) || !DOC_KEY.test(key) || !session) return null;
  const url = rpcUrl('self_document');
  if (!url) return undefined;
  try {
    const res = await fetcher(url, {
      method: 'POST',
      headers: rpcHeaders(),
      body: JSON.stringify({ p_token: token, p_session: session, p_key: key }),
      cache: 'no-store',
    });
    return res.ok ? ((await res.json()) as SelfDocument | null) : undefined;
  } catch {
    return undefined;
  }
}

/** 1050000.5 → "10,50,000.50"; whole numbers have no decimals. */
export function money(v: number): string {
  const cents = Math.round(Math.abs(v) * 100);
  const whole = String(Math.floor(cents / 100));
  const head = whole.slice(0, -3);
  const grouped = head ? `${head.replace(/\B(?=(\d{2})+$)/g, ',')},${whole.slice(-3)}` : whole;
  const frac = cents % 100;
  return (v < 0 ? '-' : '') + grouped + (frac ? `.${String(frac).padStart(2, '0')}` : '');
}

export function docText(v: unknown): string {
  if (v === null || v === undefined) return '';
  return typeof v === 'number' ? money(v) : String(v);
}

const ONES =
  ' one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen'.split(' ');
const TENS = '  twenty thirty forty fifty sixty seventy eighty ninety'.split(' ');
const en99 = (n: number) => (n < 20 ? ONES[n] : TENS[Math.floor(n / 10)] + (n % 10 ? `-${ONES[n % 10]}` : ''));
const BN =
  'শূন্য এক দুই তিন চার পাঁচ ছয় সাত আট নয় দশ এগারো বারো তেরো চৌদ্দ পনেরো ষোলো সতেরো আঠারো উনিশ বিশ একুশ বাইশ তেইশ চব্বিশ পঁচিশ ছাব্বিশ সাতাশ আটাশ উনত্রিশ ত্রিশ একত্রিশ বত্রিশ তেত্রিশ চৌত্রিশ পঁয়ত্রিশ ছত্রিশ সাঁইত্রিশ আটত্রিশ উনচল্লিশ চল্লিশ একচল্লিশ বিয়াল্লিশ তেতাল্লিশ চুয়াল্লিশ পঁয়তাল্লিশ ছেচল্লিশ সাতচল্লিশ আটচল্লিশ উনপঞ্চাশ পঞ্চাশ একান্ন বাহান্ন তিপ্পান্ন চুয়ান্ন পঞ্চান্ন ছাপ্পান্ন সাতান্ন আটান্ন উনষাট ষাট একষট্টি বাষট্টি তেষট্টি চৌষট্টি পঁয়ষট্টি ছেষট্টি সাতষট্টি আটষট্টি উনসত্তর সত্তর একাত্তর বাহাত্তর তিয়াত্তর চুয়াত্তর পঁচাত্তর ছিয়াত্তর সাতাত্তর আটাত্তর উনআশি আশি একাশি বিরাশি তিরাশি চুরাশি পঁচাশি ছিয়াশি সাতাশি আটাশি উননব্বই নব্বই একানব্বই বিরানব্বই তিরানব্বই চুরানব্বই পঁচানব্বই ছিয়ানব্বই সাতানব্বই আটানব্বই নিরানব্বই'.split(
    ' ',
  );

/** Crore, lakh, thousand, hundred and the rest, each with its word. */
function inWords(n: number, word: (n: number) => string, units: [string, string, string, string]): string {
  const parts: string[] = [];
  const crore = Math.floor(n / 10_000_000);
  if (crore) parts.push(`${crore > 99 ? inWords(crore, word, units) : word(crore)} ${units[0]}`);
  const lakh = Math.floor((n % 10_000_000) / 100_000);
  if (lakh) parts.push(`${word(lakh)} ${units[1]}`);
  const thousand = Math.floor((n % 100_000) / 1000);
  if (thousand) parts.push(`${word(thousand)} ${units[2]}`);
  const hundred = Math.floor((n % 1000) / 100);
  if (hundred) parts.push(`${word(hundred)} ${units[3]}`);
  if (n % 100) parts.push(word(n % 100));
  return parts.join(' ');
}

const taka = (v: number) => Math.floor(Math.round(Math.abs(v) * 100) / 100);

export function wordsEn(v: number): string {
  const s = inWords(taka(v), en99, ['crore', 'lakh', 'thousand', 'hundred']) || 'zero';
  return `${s[0].toUpperCase()}${s.slice(1)} taka only`;
}

export function wordsBn(v: number): string {
  return `${inWords(taka(v), (n) => BN[n], ['কোটি', 'লক্ষ', 'হাজার', 'শত']) || BN[0]} টাকা মাত্র`;
}

export function docValues(doc: SelfDocument): Record<string, string> {
  const amount = Number(doc.values.amount) || 0;
  return {
    ...Object.fromEntries(Object.entries(doc.values).map(([k, v]) => [k, docText(v)])),
    amount_in_words_en: wordsEn(amount),
    amount_in_words_bn: wordsBn(amount),
  };
}

/** Replaces each {name} with its value; unknown names become empty. */
export function fillText(text: string | null | undefined, v: Record<string, string>): string {
  return (text ?? '').replace(/\{([a-z_]+)\}/g, (_, k: string) => v[k] ?? '').trim();
}

/** The rows of a table block: left, right, bold. */
export function tableRows(kind: string | null | undefined, doc: SelfDocument): [string, string, boolean][] {
  const bn = doc.template.language !== 'en';
  const t = (en: string, b: string) => (bn ? b : en);
  if (kind === 'payments') {
    return [
      [t('Receipt · method', 'রসিদ · মাধ্যম'), t('Amount', 'পরিমাণ'), true],
      ...(doc.tables.payments ?? []).map((p): [string, string, boolean] => [
        `${docText(p.receipt_no)} · ${docText(p.method)}`,
        `${p.kind === 'refund' ? '−' : ''}৳${docText(p.amount)}`,
        false,
      ]),
    ];
  }
  if (kind === 'fees') return (doc.tables.fees ?? []).map((f) => [docText(f.name), `৳${docText(f.amount)}`, false]);
  return (
    [
      [t('Full fee', 'পূর্ণ ফি'), 'full'],
      [t('Discount', 'ছাড়'), 'discount'],
      [t('Final fee', 'চূড়ান্ত ফি'), 'final'],
      [t('Paid', 'পরিশোধিত'), 'paid'],
      [t('Due', 'বাকি'), 'due'],
    ] as const
  )
    .filter(([, k]) => docText(doc.tables.totals?.[k]) !== '')
    .map(([label, k]) => [label, `৳${docText(doc.tables.totals?.[k])}`, k === 'due']);
}
