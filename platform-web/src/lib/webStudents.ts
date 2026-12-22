import { isId, pageOf, type Query } from './webLeads';

// The students table of the institutions' website (D341); like the leads table, the address decides what it shows.

export type Summary = {
  students: number; new_month: number; mine: number; no_section: number; papers_missing: number; fee_due: number; steps_ready: number;
  not_confirmed: number; confirmed: number;
  seats: { batch_id: string; course: string; batch: string; taken: number; capacity: number }[];
  years: { id: string; name: string; status: string; is_current: boolean }[];
};

export const STUDENT_PAGE = 50;

/** `count`: the number of the summary that belongs to it; `money`: only for people who may see fees. */
export const STUDENT_CHIPS: { key: string; label: string; count?: keyof Summary; money?: boolean; hideZero?: boolean }[] = [
  { key: 'all', label: 'All', count: 'students' },
  { key: 'mine', label: 'Mine', count: 'mine' },
  { key: 'new_month', label: 'New this month', count: 'new_month' },
  { key: 'papers_missing', label: 'Papers missing', count: 'papers_missing', hideZero: true },
  { key: 'fee_due', label: 'Fee due', count: 'fee_due', money: true, hideZero: true },
  { key: 'steps_ready', label: 'Steps ready', count: 'steps_ready', hideZero: true },
  { key: 'not_confirmed', label: 'Not confirmed', count: 'not_confirmed', hideZero: true },
  { key: 'confirmed', label: 'Confirmed', count: 'confirmed', hideZero: true },
  { key: 'no_section', label: 'No section', count: 'no_section', hideZero: true },
];

export const STUDENT_SORTS: { key: string; label: string; money?: boolean }[] = [
  { key: 'newest', label: 'Newest admission' },
  { key: 'oldest', label: 'Oldest admission' },
  { key: 'name', label: 'Name A–Z' },
  { key: 'student_ref', label: 'Student ID' },
  { key: 'next_call', label: 'Next call' },
  { key: 'papers', label: 'Most papers missing' },
  { key: 'fee_due', label: 'Fee due', money: true },
];

/** The year shown: the chosen one, everything, or the current one when there is exactly one. */
export function yearOf(q: Query, years: Summary['years']): string | null {
  if (q.year === 'all') return null;
  if (isId(q.year) && years.some((y) => y.id === q.year)) return q.year;
  const now = years.filter((y) => y.is_current);
  return now.length === 1 ? now[0].id : null;
}

export function studentParams(q: Query, year: string | null, money: boolean): Record<string, unknown> {
  const p: Record<string, unknown> = { limit: STUDENT_PAGE, offset: (pageOf(q) - 1) * STUDENT_PAGE };
  const allowed = (x: { key: string; money?: boolean }) => money || !x.money;
  p.chip = STUDENT_CHIPS.some((c) => c.key === q.chip && allowed(c)) ? q.chip : 'all';
  p.sort = STUDENT_SORTS.some((s) => s.key === q.sort && allowed(s)) ? q.sort : 'newest';
  if (isId(q.course)) p.course_id = q.course;
  if (isId(q.batch)) p.batch_id = q.batch;
  if (year) p.year_id = year;
  const text = q.q?.trim();
  if (text) p.q = text.slice(0, 100);
  return p;
}

const KEEP = ['q', 'chip', 'year', 'course', 'batch', 'sort', 'page', 'lead'];

/** The same page with some parts changed; anything but the open student goes back to page 1. */
export function studentsHref(q: Query, change: Query): string {
  const next: Query = { ...q, ...change };
  if (!('page' in change) && Object.keys(change).some((k) => k !== 'lead')) delete next.page;
  const s = new URLSearchParams();
  for (const k of KEEP) if (next[k]) s.set(k, next[k]!);
  const text = s.toString();
  return text ? `/app/students?${text}` : '/app/students';
}
