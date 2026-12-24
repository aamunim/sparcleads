import { isId, type Query } from './webLeads';

// Reports of the institutions' website (D342): the app's numbers for a period, one page instead of tabs.

type Named = { name: string; name_bn?: string | null };
type Counted = Named & { leads: number; admitted: number };
export type Totals = { leads: number; admitted: number; calls: number; connected: number; fees: number | null };
export type Trend = { money: boolean; days: (Totals & { day: string })[]; now: Totals; before: Totals };
export type HeatCell = { dow: number; hour: number; calls: number; connected: number };
export type Report = {
  team_view: boolean;
  summary: {
    new: number; contacted: number; admitted: number; cohort_admitted: number; not_now: number; days_to_admit: number | null;
    calls: number; connected: number; talk_sec: number; avg_call: number; days: number;
  };
  pipeline: (Named & { stage_id: string; all: number; period: number })[];
  visits: { visited: number; missed: number; planned: number; visited_admitted: number; not_visited: number; not_visited_admitted: number };
  sources: Counted[]; campaigns: Counted[];
  team: { user_id: string; name: string; given: number; calls: number; connected: number; talk_sec: number; admitted: number; overdue: number }[] | null;
  added_by: { name: string; leads: number; imported: number }[];
  lost_reasons: (Named & { count: number })[]; lost_from: (Named & { count: number })[];
};

export type WaCount = { key?: string; name?: string | null; opens: number; sent: number; called: number; estimated: number; unknown: number; replied: number };
/** `wa_opens_report` (D386): how often WhatsApp was opened for a lead, and what came of it. */
export type WaReport = { total: WaCount; people: WaCount[]; days: WaCount[]; sources: WaCount[]; templates: WaCount[] };

export const WA_SOURCES: Record<string, string> = { lead_page: 'Lead page', lead_list: 'Leads list', board: 'Board', template: 'Template', other: 'Other' };

/** The table to download: one line for each person, day, place and template, the total first (D387). */
export function waCsv(r: WaReport, t: (s: string) => string): unknown[][] {
  const line = (part: string, name: string, x: WaCount) => [part, name, x.opens, x.sent, x.called, x.estimated, x.unknown, x.replied];
  return [
    ['Part', 'Name', 'Opened', 'Sent', 'Called', 'Probably sent', 'Not sure', 'Replied'].map(t),
    line(t('Total'), '', r.total),
    ...r.people.map((x) => line(t('Person'), x.name ?? '', x)),
    ...r.days.map((x) => line(t('Day'), x.key ?? '', x)),
    ...r.sources.map((x) => line(t('Opened from'), t(WA_SOURCES[x.key ?? ''] ?? 'Other'), x)),
    ...r.templates.map((x) => line(t('Template'), x.name ?? '', x)),
  ];
}

export const PERIODS = [
  { key: 'week', label: 'This week' }, { key: 'month', label: 'This month' }, { key: 'last_month', label: 'Last month' },
  { key: '30', label: 'Last 30 days' }, { key: 'year', label: 'This year' },
];

const DAY = 86_400_000;
export const plusDays = (day: string, n: number) => new Date(Date.parse(`${day}T00:00:00Z`) + n * DAY).toISOString().slice(0, 10);
export const daysBetween = (from: string, to: string) => Math.round((Date.parse(`${to}T00:00:00Z`) - Date.parse(`${from}T00:00:00Z`)) / DAY);

export function todayIn(timeZone: string, now = new Date()): string {
  return new Intl.DateTimeFormat('en-CA', { timeZone, year: 'numeric', month: '2-digit', day: '2-digit' }).format(now);
}

const isDay = (v: string | undefined): v is string => {
  if (!v || !/^\d{4}-\d{2}-\d{2}$/.test(v)) return false;
  const at = Date.parse(`${v}T00:00:00Z`);
  return !Number.isNaN(at) && new Date(at).toISOString().slice(0, 10) === v;
};

/** The dates of a period on the institution's clock; weeks start on Saturday. Own dates win when both are right. */
export function periodOf(q: Query, today: string): { key: string; from: string; to: string } {
  if (isDay(q.from) && isDay(q.to) && q.from <= q.to && daysBetween(q.from, q.to) <= 366) return { key: 'own', from: q.from, to: q.to };
  const first = `${today.slice(0, 8)}01`;
  switch (q.period) {
    case 'week': return { key: 'week', from: plusDays(today, -((new Date(`${today}T00:00:00Z`).getUTCDay() + 1) % 7)), to: today };
    case 'last_month': { const end = plusDays(first, -1); return { key: 'last_month', from: `${end.slice(0, 8)}01`, to: end }; }
    case '30': return { key: '30', from: plusDays(today, -29), to: today };
    case 'year': return { key: 'year', from: `${today.slice(0, 4)}-01-01`, to: today };
    default: return { key: 'month', from: first, to: today };
  }
}

/** The day by day numbers go back 200 days at most: a longer period shows its last 200. */
export const trendFrom = (from: string, to: string) => (daysBetween(from, to) >= 200 ? plusDays(to, -199) : from);

export const percent = (part: number, whole: number): number | null => (whole > 0 ? Math.round((part * 100) / whole) : null);

/** Up or down in percent against the time before; null when there was nothing to compare with. */
export const change = (now: number, before: number): number | null => (before > 0 ? Math.round(((now - before) * 100) / before) : null);

export function reportsHref(q: Query, part: Query): string {
  const next: Query = { ...q, ...part };
  if ('period' in part) { delete next.from; delete next.to; }
  const s = new URLSearchParams();
  for (const k of ['period', 'from', 'to', 'person', 'course']) if (next[k]) s.set(k, next[k]!);
  if (next.person && !isId(next.person)) s.delete('person');
  if (next.course && !isId(next.course)) s.delete('course');
  const text = s.toString();
  return text ? `/app/reports?${text}` : '/app/reports';
}

/** A round top for the axis, so that the lines do not touch the edge. */
export function niceMax(n: number): number {
  if (n <= 4) return 4;
  const p = 10 ** Math.floor(Math.log10(n));
  return ([1, 2, 4, 5, 10].find((m) => m * p >= n) ?? 10) * p;
}

/** Saturday first, as the week in Bangladesh. */
export const WEEK = [{ dow: 6, label: 'Sat' }, { dow: 0, label: 'Sun' }, { dow: 1, label: 'Mon' }, { dow: 2, label: 'Tue' }, { dow: 3, label: 'Wed' }, { dow: 4, label: 'Thu' }, { dow: 5, label: 'Fri' }];

export function heatHours(cells: HeatCell[]): number[] {
  const hours = cells.map((c) => c.hour);
  const a = Math.min(9, ...hours);
  const b = Math.max(20, ...hours);
  return Array.from({ length: b - a + 1 }, (_, i) => a + i);
}
