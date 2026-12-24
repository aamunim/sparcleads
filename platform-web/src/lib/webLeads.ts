import type { Tone } from './consoleUi';
import { MORE, MORE_KEYS, moreInUse, moreValue, OWN_FILTER, ownPicks } from './webLeadFilters';

// The leads table of the institutions' website (D339): the address decides what it shows, so every view can be linked and reloaded.

export type Query = Record<string, string | undefined>;
export const PAGE_SIZE = 50;

export const CHIPS: { key: string; label: string; p: Record<string, unknown> }[] = [
  { key: 'open', label: 'All open', p: {} },
  { key: 'mine', label: 'Mine', p: {} },
  { key: 'late', label: 'Late', p: { next_call: 'overdue' } },
  { key: 'today', label: 'Today', p: { next_call: 'today' } },
  { key: 'no_call', label: 'No next call', p: { next_call: 'not_set' } },
  { key: 'new', label: 'New', p: { sort: 'newest' } },
  { key: 'starred', label: 'Starred', p: { starred: true } },
  { key: 'closed', label: 'Closed', p: { closed: 'only' } },
];

export const SORTS: { key: string; label: string }[] = [
  { key: 'next_call', label: 'Next call' },
  { key: 'newest', label: 'Added: newest' },
  { key: 'oldest', label: 'Added: oldest' },
  { key: 'name', label: 'Name A–Z' },
  { key: 'not_contacted_longest', label: 'Not contacted longest' },
  { key: 'recently_contacted', label: 'Recently contacted' },
  { key: 'score', label: 'Highest score first' },
];

/** `more`: what has to be read besides the list for this column. */
export const COLUMNS: { key: string; label: string; on: boolean; sort?: string; more?: string }[] = [
  { key: 'phone', label: 'Phone', on: true },
  { key: 'stage', label: 'Stage', on: true },
  { key: 'rating', label: 'Interest', on: true },
  { key: 'course', label: 'Course', on: true },
  { key: 'source', label: 'Source', on: false },
  { key: 'who', label: 'With', on: true },
  { key: 'next', label: 'Next call', on: true, sort: 'next_call' },
  { key: 'touch', label: 'Last call or note', on: true, sort: 'recently_contacted' },
  { key: 'score', label: 'Score', on: false, sort: 'score' },
  { key: 'chance', label: 'AI chance', on: false },
  { key: 'added', label: 'Added', on: false, sort: 'newest' },
  { key: 'since', label: 'Days in stage', on: false },
  { key: 'papers', label: 'Papers', on: false },
  { key: 'tags', label: 'Tags', on: false, more: 'lead_tags(tag_id)' },
  { key: 'area', label: 'Area', on: false, more: 'area' },
  { key: 'guardian', label: 'Guardian', on: false, more: 'guardian_name, guardian_phone' },
  { key: 'whatsapp', label: 'WhatsApp', on: false },
  { key: 'email', label: 'Email', on: false, more: 'email' },
  { key: 'campaign', label: 'Campaign', on: false, more: 'campaign_id' },
  { key: 'type', label: 'Lead type', on: false, more: 'lead_type_id' },
  { key: 'branch', label: 'Branch', on: false, more: 'branch_id' },
  { key: 'referred', label: 'Referred by', on: false, more: 'referred_by' },
  { key: 'admitted', label: 'Admitted', on: false },
];
/** The institution's own fields (D229) are columns too: "own_" and the field's key. */
export const OWN = 'own_';
export const COLS_COOKIE = 'web_lead_cols';

/** What to read of the leads themselves for these columns; null when the list has it all. */
export function moreColumns(columns: string[]): string | null {
  const want = COLUMNS.filter((c) => c.more && columns.includes(c.key)).map((c) => c.more!);
  if (columns.some((c) => c.startsWith(OWN))) want.push('custom');
  return want.length ? ['id', ...want].join(', ') : null;
}

/** The chosen columns, in the table's order; the first choice of a person is ours. `own` are the keys of the institution's own fields. */
export function columnsFrom(cookie: string | undefined, own: string[] = []): string[] {
  const all = [...COLUMNS.map((c) => c.key), ...own.map((k) => OWN + k)];
  if (cookie === undefined) return COLUMNS.filter((c) => c.on).map((c) => c.key);
  const want = cookie.split('.');
  return all.filter((k) => want.includes(k));
}

export const RATING: Record<string, { label: string; tone: Tone }> = {
  hot: { label: 'Hot', tone: 'danger' }, warm: { label: 'Warm', tone: 'warn' }, cold: { label: 'Cold', tone: 'info' },
};

export const OUTCOME: Record<string, string> = {
  connected: 'Connected', no_answer: 'No answer', busy: 'Busy', switched_off: 'Switched off', wrong_number: 'Wrong number',
  call_back: 'Call back later', missed: 'Missed call', rejected: 'Rejected', message: 'Message',
};

const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
export const isId = (v: string | undefined): v is string => !!v && UUID.test(v);

export type View = { id: string; name: string; filters: Record<string, unknown>; sort: string | null; chip: boolean };

export const pageOf = (q: Query) => Math.max(1, Math.min(100_000, Math.trunc(Number(q.page)) || 1));

/** What `leads_list` is asked for. A saved view gives its filters; a choice on the page narrows or replaces them. */
export function listParams(q: Query, me: string, view: View | null = null): Record<string, unknown> {
  const p: Record<string, unknown> = { ...(view?.filters ?? {}) };
  for (const k of ['q', 'ids', 'ids_only', 'limit', 'offset', 'group', 'recent']) delete p[k];
  if (view?.sort) p.sort = view.sort;
  const chip = CHIPS.find((c) => c.key === q.chip);
  if (chip) Object.assign(p, chip.p);
  if (q.chip === 'mine') p.assigned_to = [me];
  const one = (key: string, value: string | undefined, ok: boolean) => { if (ok) p[key] = [value]; };
  one('stage_ids', q.stage, isId(q.stage));
  one('source_ids', q.source, isId(q.source));
  one('course_ids', q.course, isId(q.course));
  one('assigned_to', q.who, isId(q.who) || q.who === 'none');
  one('ratings', q.rating, !!q.rating && (q.rating in RATING || q.rating === 'none'));
  for (const f of MORE) {
    const v = moreValue(f, q[f.key]);
    if (v !== undefined) p[f.arg] = v;
  }
  const own = ownPicks(q);
  if (own) p.fields = { ...(p.fields as object | undefined), ...own };
  if (SORTS.some((s) => s.key === q.sort)) p.sort = q.sort;
  p.sort ??= 'next_call';
  const text = q.q?.trim();
  if (text) {
    p.q = text.slice(0, 100);
    if (q.notes === '1') p.notes_too = true;
  }
  p.limit = PAGE_SIZE;
  p.offset = (pageOf(q) - 1) * PAGE_SIZE;
  return p;
}

const KEEP = ['q', 'notes', 'view', 'chip', 'stage', 'rating', 'source', 'course', 'who', ...MORE_KEYS, 'sort', 'page', 'lead'];

/** The same page with some parts changed; an empty value drops one. Anything but the open lead goes back to page 1. */
export function hrefWith(q: Query, change: Query): string {
  const next: Query = { ...q, ...change };
  if (!('page' in change) && Object.keys(change).some((k) => k !== 'lead')) delete next.page;
  const s = new URLSearchParams();
  for (const k of [...KEEP.slice(0, -3), ...Object.keys(next).filter((x) => x.startsWith(OWN_FILTER)).sort(), ...KEEP.slice(-3)]) if (next[k]) s.set(k, next[k]!);
  const text = s.toString();
  return text ? `/app/leads?${text}` : '/app/leads';
}

export const filtered = (q: Query) => ['q', 'view', 'stage', 'rating', 'source', 'course', 'who'].some((k) => q[k]) || !!(q.chip && q.chip !== 'open') || moreInUse(q).length > 0 || !!ownPicks(q);

/** The number for a WhatsApp link: "01711…" and "+88017…" both become "88017…". */
export function waLink(number: string | null | undefined): string | null {
  const d = (number ?? '').replace(/\D/g, '');
  if (d.length < 8) return null;
  return `https://wa.me/${d.startsWith('0') && d.length === 11 ? `88${d}` : d}`;
}

/** A moment, short, in the institution's own time. */
export function when(iso: string | null | undefined, lang: 'en' | 'bn', timeZone: string, now: Date = new Date()): string {
  if (!iso) return '';
  const d = new Date(iso);
  const year = (x: Date) => x.toLocaleString('en-GB', { timeZone, year: 'numeric' });
  return d.toLocaleString(lang === 'bn' ? 'bn-BD' : 'en-GB', {
    timeZone, day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit', hour12: true, numberingSystem: 'latn',
    ...(year(d) === year(now) ? {} : { year: 'numeric' }),
  });
}
