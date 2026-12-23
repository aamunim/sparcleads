import type { T } from './consoleText';
import { OUTCOME } from './webLeads';
import { plusDays } from './webReports';

// The Report Builder on the website (D351). A report is kept as the app keeps it, so a saved one opens in both.

export const SOURCES = [
  { key: 'leads', label: 'Leads' }, { key: 'admissions', label: 'Admissions' }, { key: 'payments', label: 'Admission-time money' },
  { key: 'calls', label: 'Calls' }, { key: 'followups', label: 'Next calls' },
] as const;
export type Source = (typeof SOURCES)[number]['key'];

const MEASURES: Record<Source, Record<string, string>> = {
  leads: { count: 'How many', rate: 'Admitted %', median_days: 'Middle days to admission' },
  admissions: { count: 'How many', median_days: 'Middle days to admission', avg_days: 'Average days to admission' },
  payments: { count: 'How many', sum: 'Total taka', avg: 'Average taka' },
  calls: { count: 'How many', rate: 'Answered %', sum: 'Minutes of talk', avg: 'Average minutes' },
  followups: { count: 'How many', rate: 'Done %', avg_days: 'Average days late' },
};
export const measures = (s: Source) => Object.entries(MEASURES[s]).map(([key, label]) => ({ key, label }));

const DIMS: Record<string, string> = {
  stage: 'Stage', course: 'Course', source: 'Source', campaign: 'Campaign', branch: 'Branch', department: 'Department', person: 'Person', detail: '',
  day: 'Day', week: 'Week', month: 'Month', weekday: 'Day of the week', hour: 'Hour',
};
const DETAIL: Partial<Record<Source, string>> = { calls: 'Result of the call', payments: 'Paid by', followups: 'Status' };
export type OwnDim = { dim: string; entity: string; type: string; label_en: string; label_bn: string; options: { key: string; label_en: string | null; label_bn: string | null }[] };

/** A lead's own fields fit every source, a student's admissions and money, a payment's only money. */
export function fits(dim: string, s: Source): boolean {
  if (dim.startsWith('field:lead.')) return true;
  if (dim.startsWith('field:student.')) return s === 'admissions' || s === 'payments';
  if (dim.startsWith('field:payment.')) return s === 'payments';
  return dim === 'detail' ? !!DETAIL[s] : dim in DIMS;
}
export function dims(s: Source, own: OwnDim[], departments: boolean, bangla: boolean): { key: string; label: string; own: boolean }[] {
  return [
    ...Object.entries(DIMS).filter(([k]) => fits(k, s) && (k !== 'department' || departments)).map(([key, label]) => ({ key, label: label || DETAIL[s]!, own: false })),
    ...own.filter((f) => fits(f.dim, s)).map((f) => ({ key: f.dim, label: (bangla && f.label_bn) || f.label_en, own: true })),
  ];
}

export const BUILDER_PERIODS = [
  { key: 'today', label: 'Today' }, { key: 'week', label: 'This week' }, { key: 'month', label: 'This month' },
  { key: 'lastmonth', label: 'Last month' }, { key: '30', label: 'Last 30 days' }, { key: 'year', label: 'This year' },
];
/** The app's periods on the institution's clock; weeks start on Saturday. */
export function builderPeriod(key: string, today: string): { from: string; to: string } {
  const first = `${today.slice(0, 8)}01`;
  switch (key) {
    case 'today': return { from: today, to: today };
    case 'week': return { from: plusDays(today, -((new Date(`${today}T00:00:00Z`).getUTCDay() + 1) % 7)), to: today };
    case 'lastmonth': { const end = plusDays(first, -1); return { from: `${end.slice(0, 8)}01`, to: end }; }
    case '30': return { from: plusDays(today, -29), to: today };
    case 'year': return { from: `${today.slice(0, 4)}-01-01`, to: today };
    default: return { from: first, to: today };
  }
}

export type Filters = { course_ids?: string[]; source_ids?: string[]; branch_ids?: string[]; department_ids?: string[]; stage_ids?: string[]; event_ids?: string[]; fields?: Record<string, string[]> };
export const FILTER_KEYS = ['course_ids', 'source_ids', 'branch_ids', 'department_ids', 'stage_ids', 'event_ids'] as const;
export type Config = { source: Source; measure: string; group_by: string[]; period: string; prev_year: boolean; chart: string; filters: Filters };

const texts = (x: unknown): string[] => (Array.isArray(x) ? x.filter((v): v is string => typeof v === 'string') : []);

/** What was saved or came with the address, with only what fits its source. */
export function configFrom(x: unknown): Config {
  const o = (x && typeof x === 'object' ? x : {}) as Record<string, unknown>;
  const source = SOURCES.find((s) => s.key === o.source)?.key ?? 'leads';
  const f = (o.filters && typeof o.filters === 'object' ? o.filters : {}) as Record<string, unknown>;
  const fields = Object.fromEntries(Object.entries((f.fields && typeof f.fields === 'object' ? f.fields : {}) as Record<string, unknown>).map(([k, v]) => [k, texts(v)] as const).filter(([k, v]) => v.length && fits(k, source)).slice(0, 5));
  const filters: Filters = {};
  for (const k of FILTER_KEYS) if (texts(f[k]).length) filters[k] = texts(f[k]);
  if (Object.keys(fields).length) filters.fields = fields;
  return {
    source, measure: typeof o.measure === 'string' && o.measure in MEASURES[source] ? o.measure : 'count',
    group_by: Array.isArray(o.group_by) ? [...new Set(texts(o.group_by).filter((d) => fits(d, source)))].slice(0, 2) : ['course'],
    period: BUILDER_PERIODS.some((p) => p.key === o.period) ? String(o.period) : 'month',
    prev_year: o.prev_year === true || o.prev_year === 'true', chart: typeof o.chart === 'string' ? o.chart : 'table', filters,
  };
}
export function readConfig(text: string | undefined): Config {
  try { return configFrom(JSON.parse(text ?? '{}')); } catch { return configFrom(null); }
}
export const builderHref = (c: Config, report?: string | null) => `/app/reports/builder?${report ? `report=${report}&` : ''}c=${encodeURIComponent(JSON.stringify(c))}`;
export const filterCount = (f: Filters) => FILTER_KEYS.reduce((n, k) => n + (f[k]?.length ?? 0), 0) + Object.values(f.fields ?? {}).reduce((n, v) => n + v.length, 0);

export type Label = { name: string; name_bn?: string | null } | null;
export type Row = { k1: string | null; l1: Label; k2: string | null; l2: Label; n: number; v: number | null; pn: number | null; pv: number | null };
export type Result = { source: Source; measure: string; group_by: string[]; from: string; to: string; prev_year: boolean; total: { n: number; v: number | null; pn: number | null; pv: number | null }; rows: Row[]; truncated: boolean };

const WEEKDAYS = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
export const STATUS: Record<string, string> = { done: 'Done', pending: 'Waiting', missed: 'Missed', cancelled: 'Cancelled', rescheduled: 'Moved' };

/** What a group is called in the table. */
export function keyName(source: Source, dim: string, key: string | null, label: Label, t: T, bangla: boolean): string {
  if (key === null) return '—';
  const date = (iso: string, o: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat(bangla ? 'bn-BD-u-nu-latn' : 'en-GB', { ...o, timeZone: 'UTC' }).format(new Date(`${iso}T00:00:00Z`));
  switch (dim) {
    case 'weekday': return t(WEEKDAYS[Number(key) - 1] ?? key);
    case 'hour': return `${key}:00`;
    case 'day': return date(key, { day: 'numeric', month: 'short', year: 'numeric' });
    case 'week': return t('Week of {0}', date(key, { day: 'numeric', month: 'short', year: 'numeric' }));
    case 'month': return date(`${key}-01`, { month: 'long', year: 'numeric' });
    case 'detail': return source === 'calls' && OUTCOME[key] ? t(OUTCOME[key]) : source === 'followups' && STATUS[key] ? t(STATUS[key]) : key;
    default: return (bangla && label?.name_bn?.trim()) || label?.name || '—';
  }
}

export function show(v: number | null, source: Source, measure: string): string {
  if (v === null) return '—';
  const n = Number(v);
  if (measure === 'rate') return `${n.toFixed(1)}%`;
  if (measure === 'median_days' || measure === 'avg_days') return n.toFixed(1);
  const text = n.toLocaleString('en-IN', { maximumFractionDigits: Number.isInteger(n) ? 0 : 2 });
  return source === 'payments' && measure !== 'count' ? `৳${text}` : text;
}

/** Two groups as a grid; null when there are too many columns to read. */
export function gridOf(rows: Row[], most = 24): { rows: string[]; cols: string[]; at: Map<string, Row> } | null {
  const id = (k: string | null) => k ?? '';
  const a = [...new Set(rows.map((r) => id(r.k1)))];
  const b = [...new Set(rows.map((r) => id(r.k2)))];
  return b.length > most ? null : { rows: a, cols: b, at: new Map(rows.map((r) => [`${id(r.k1)}|${id(r.k2)}`, r])) };
}
export const TIME_DIMS = ['day', 'week', 'month', 'weekday', 'hour'];
