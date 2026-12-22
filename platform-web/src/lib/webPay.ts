import { customToSave, EMPTY, isHidden, isRequired, ownProblems, type FieldDef, type Rules } from './webForm';
import { zonedIso } from './webActs';

// Taking a payment on the website (D346): what the form shows, what is wrong, and the row for record_payment.

type Course = { id: string; name: string; name_bn: string | null; total: number; mine: boolean };
type Talk = { course_id: string; course: string; course_bn: string | null; status: string; paid: number; numbers: { final: number } };
export type PayInfo = {
  enabled: boolean; can_take: boolean; stage_kind: string; methods: { name: string; txn: boolean }[]; college_receipt: 'hide' | 'optional' | 'required';
  backdate_days: number; courses: Course[]; negotiations: Talk[];
};
export type PayValues = { course_id: string; amount: string; method: string; txn_id: string; college_receipt_no: string; paid_at: string; note: string; custom: Record<string, string> };
export type PayCourse = { id: string; name: string; name_bn: string | null; due: number };

/** Payments are taken from open leads and admitted students. */
export const canPay = (x: PayInfo): boolean => x.enabled && x.can_take && ['open', 'won'].includes(x.stage_kind) && payCourses(x).length > 0;

/** The courses a payment can be for, the likeliest first. After admission only the course of the locked fee is left. */
export function payCourses(x: PayInfo): PayCourse[] {
  const talks = x.negotiations.map((n) => ({ id: n.course_id, name: n.course, name_bn: n.course_bn, due: Math.max(0, n.numbers.final - n.paid) }));
  if (x.stage_kind === 'won') return talks.slice(0, 1);
  return [...talks, ...x.courses.filter((c) => !talks.some((n) => n.id === c.id)).map((c) => ({ id: c.id, name: c.name, name_bn: c.name_bn, due: Number(c.total) }))];
}

/** "১২,৫০০" or "12500.50" as a number; null when it is not one. */
export function money(s: string): number | null {
  const v = s.replace(/[০-৯]/g, (d) => String('০১২৩৪৫৬৭৮৯'.indexOf(d))).replace(/[,\s৳]/g, '');
  return /^\d{1,9}(\.\d{1,2})?$/.test(v) ? Number(v) : null;
}

const own = (v: PayValues) => ({ ...EMPTY, custom: v.custom });

export function payProblems(v: PayValues, x: PayInfo, r: Rules, defs: FieldDef[]): Record<string, string> {
  const p: Record<string, string> = {};
  const course = payCourses(x).find((c) => c.id === v.course_id);
  const amount = money(v.amount);
  if (!course) p.course = 'Choose a course.';
  if (!amount) p.amount = 'Write the amount.'; else if (course && amount > course.due) p.amount = 'This is more than what is due.';
  const method = x.methods.find((m) => m.name === v.method);
  if (!method) p.method = 'Choose how it was paid.';
  if (method?.txn && !v.txn_id.trim()) p.txn_id = 'Write the transaction ID.';
  if (x.college_receipt === 'required' && !v.college_receipt_no.trim()) p.college_receipt_no = 'Fill this in.';
  if (!isHidden(r, 'note') && isRequired(r, 'note') && !v.note.trim()) p.note = 'Fill this in.';
  return { ...p, ...ownProblems(own(v), r, defs) };
}

export function payRow(v: PayValues, x: PayInfo, r: Rules, defs: FieldDef[], timeZone: string, request: string): Record<string, unknown> {
  const row: Record<string, unknown> = { request_id: request, course_id: v.course_id, amount: money(v.amount), method: v.method };
  const put = (k: string, s: string) => { if (s.trim()) row[k] = s.trim(); };
  if (x.methods.find((m) => m.name === v.method)?.txn) put('txn_id', v.txn_id);
  if (x.college_receipt !== 'hide') put('college_receipt_no', v.college_receipt_no);
  put('note', v.note);
  const at = v.paid_at && zonedIso(v.paid_at, timeZone);
  if (at) row.paid_at = at;
  if (defs.length) row.custom = customToSave(own(v), r, defs, {}) ?? {};
  return row;
}

/** What the browser sent, made safe to read. */
export function readPay(x: unknown): PayValues {
  const o = (x && typeof x === 'object' ? x : {}) as Record<string, unknown>;
  const s = (k: string) => (typeof o[k] === 'string' ? (o[k] as string).slice(0, 500) : '');
  return {
    course_id: s('course_id'), amount: s('amount'), method: s('method'), txn_id: s('txn_id'), college_receipt_no: s('college_receipt_no'), paid_at: s('paid_at'), note: s('note'),
    custom: Object.fromEntries(Object.entries((o.custom ?? {}) as Record<string, unknown>).filter((e): e is [string, string] => typeof e[1] === 'string')),
  };
}
