import type { T } from './consoleText';
import { OUTCOME } from './webLeads';
import { daysBetween, plusDays } from './webReports';

// Comparing people and periods on the website (D352, §4.8). Kept as the app keeps it, so a saved comparison opens in both.

export const METRICS: Record<string, string> = {
  calls: 'Calls', connected: 'Answered calls', talk_sec: 'Talk time', avg_call_sec: 'Average answered call', wa_calls: 'WhatsApp calls',
  wa_messages: 'Messages', leads_added: 'Leads added', stage_moves: 'Stage changes', notes: 'Notes', followups_done: 'Follow-ups done',
  visits_done: 'Campus visits', admitted: 'Admissions', not_now: 'Not Now', fees: 'Fees taken', app_sec: 'App time', active_days: 'Active days',
  calls_per_admission: 'Calls per admission', response_min: 'Response time (min)',
};
export const FIRST_METRICS = ['calls', 'talk_sec', 'leads_added', 'followups_done', 'admitted'];
/** These have no single records behind them. */
export const hasRecords = (m: string) => m !== 'app_sec' && m !== 'active_days';

export const SPANS: Record<string, string> = {
  today: 'Today', yesterday: 'Yesterday', thisweek: 'This week', lastweek: 'Last week', thismonth: 'This month', lastmonth: 'Last month',
  thisquarter: 'This quarter', lastquarter: 'Last quarter', thisyear: 'This year', lastyear: 'Last year', last7: 'Last 7 days', last30: 'Last 30 days', last90: 'Last 90 days',
};
export const SPANS_B: Record<string, string> = { previous: 'Same length just before', sameyear: 'Same dates last year', ...SPANS };

export type Span = { from: string; to: string };
const monthStart = (day: string, back = 0) => {
  const d = new Date(`${day.slice(0, 8)}01T00:00:00Z`);
  d.setUTCMonth(d.getUTCMonth() - back);
  return d.toISOString().slice(0, 10);
};
/** The same date a year back; 29 February becomes the 28th. */
const yearBack = (day: string) => {
  const y = String(Number(day.slice(0, 4)) - 1);
  return day.slice(5) === '02-29' ? `${y}-02-28` : y + day.slice(4);
};
/** Weeks start on Saturday, quarters are calendar quarters. */
export function span(key: string, today: string): Span {
  const week = plusDays(today, -((new Date(`${today}T00:00:00Z`).getUTCDay() + 1) % 7));
  const quarter = monthStart(today, (Number(today.slice(5, 7)) - 1) % 3);
  const year = Number(today.slice(0, 4));
  switch (key) {
    case 'today': return { from: today, to: today };
    case 'yesterday': return { from: plusDays(today, -1), to: plusDays(today, -1) };
    case 'thisweek': return { from: week, to: today };
    case 'lastweek': return { from: plusDays(week, -7), to: plusDays(week, -1) };
    case 'lastmonth': return { from: monthStart(today, 1), to: plusDays(monthStart(today), -1) };
    case 'thisquarter': return { from: quarter, to: today };
    case 'lastquarter': return { from: monthStart(quarter, 3), to: plusDays(quarter, -1) };
    case 'thisyear': return { from: `${year}-01-01`, to: today };
    case 'lastyear': return { from: `${year - 1}-01-01`, to: `${year - 1}-12-31` };
    case 'last7': return { from: plusDays(today, -6), to: today };
    case 'last30': return { from: plusDays(today, -29), to: today };
    case 'last90': return { from: plusDays(today, -89), to: today };
    default: return { from: monthStart(today), to: today };
  }
}
export function spanB(key: string, a: Span, today: string): Span {
  if (key === 'previous') return { from: plusDays(a.from, -(daysBetween(a.from, a.to) + 1)), to: plusDays(a.from, -1) };
  if (key === 'sameyear') return { from: yearBack(a.from), to: yearBack(a.to) };
  return span(key, today);
}

export type Group = { name: string; kind: string; leader_id?: string; team_id?: string };
export const PICKS = ['course_ids', 'source_ids', 'branch_ids'] as const;
export type Compare = {
  people: string[]; names: Record<string, string>; groups: Group[]; period_a: string; period_b: string; metrics: string[]; team_history: string;
  filters: { [K in (typeof PICKS)[number]]?: string[] };
};
const texts = (x: unknown): string[] => (Array.isArray(x) ? x.filter((v): v is string => typeof v === 'string') : []);
const dict = (x: unknown) => (x && typeof x === 'object' && !Array.isArray(x) ? x : {}) as Record<string, unknown>;

/** What was saved or came with the address, with only what is known here. */
export function compareFrom(x: unknown): Compare {
  const o = dict(x);
  const metrics = [...new Set(texts(o.metrics).filter((m) => m in METRICS))];
  const f = dict(o.filters);
  const text = (v: unknown) => (typeof v === 'string' ? v : undefined);
  return {
    people: [...new Set(texts(o.people))],
    names: Object.fromEntries(Object.entries(dict(o.names)).filter((e): e is [string, string] => typeof e[1] === 'string')),
    groups: (Array.isArray(o.groups) ? o.groups : []).map(dict).filter((g) => ['all', 'leader', 'team'].includes(String(g.kind))).map((g) => ({
      name: text(g.name) ?? '', kind: String(g.kind), ...(text(g.leader_id) && { leader_id: text(g.leader_id) }), ...(text(g.team_id) && { team_id: text(g.team_id) }),
    })),
    period_a: String(o.period_a) in SPANS ? String(o.period_a) : 'thismonth',
    period_b: String(o.period_b) in SPANS_B ? String(o.period_b) : 'previous',
    metrics: metrics.length ? metrics : FIRST_METRICS,
    team_history: o.team_history === 'current' ? 'current' : 'then',
    filters: Object.fromEntries(PICKS.map((k) => [k, texts(f[k])]).filter(([, v]) => v.length)),
  };
}
export function readCompare(text: string | undefined): Compare {
  try { return compareFrom(JSON.parse(text ?? '{}')); } catch { return compareFrom(null); }
}
export const compareHref = (c: Compare, report?: string | null, metric?: string) =>
  `/app/reports/compare?${report ? `report=${report}&` : ''}${metric ? `m=${metric}&` : ''}c=${encodeURIComponent(JSON.stringify(c))}`;
export const chosen = (c: Compare) => c.people.length + c.groups.length > 0;
/** What `compare_report` is asked, with today's dates. */
export function compareAsk(c: Compare, today: string) {
  const a = span(c.period_a, today);
  return { people: c.people, groups: c.groups, metrics: c.metrics, team_history: c.team_history, filters: c.filters, a, b: spanB(c.period_b, a, today) };
}

export type Numbers = Record<string, number | null>;
export type PeriodInfo = Span & { days: number; work_days: number };
export type CompareRow = {
  id: string; kind: string; name: string; user_id: string | null; members: number; a: Numbers | null; b: Numbers | null;
  avg_a: Numbers | null; avg_b: Numbers | null; rank_a: Record<string, number> | null; rank_b: Record<string, number> | null; overall_a: number | null; overall_b: number | null;
};
export type CompareResult = {
  metrics: string[]; lower: string[]; money: boolean; a: PeriodInfo; b: PeriodInfo; people_count: number; hidden: number; unfiltered: string[];
  rows: CompareRow[]; total: { a: Numbers | null; b: Numbers | null }; up: { name: string; pct: number }[]; down: { name: string; pct: number }[];
};
export type CompareTrend = { metric: string; step: number; a: { buckets: string[] }; b: { buckets: string[] }; total: { a: (number | null)[] | null; b: (number | null)[] | null }; more: boolean };
export type View = 'total' | 'day' | 'work';

/** Averages are fair already; only counts and sums are divided by the days. */
const FAIR = ['avg_call_sec', 'calls_per_admission', 'response_min'];
export function scaled(m: string, v: number | null | undefined, view: View, p: PeriodInfo): number | null {
  if (v === null || v === undefined) return null;
  if (view === 'total' || FAIR.includes(m)) return Number(v);
  const days = view === 'work' ? p.work_days : p.days;
  return days > 0 ? Number(v) / days : null;
}
export const unequal = (r: CompareResult) => r.a.days !== r.b.days || r.a.work_days !== r.b.work_days;
export const pct = (a: number | null, b: number | null) => (a === null || b === null || b === 0 ? null : Math.round(((a - b) * 100) / Math.abs(b)));
/** "▲12%" and whether that is good news; for some activities less is better. */
export function moved(a: number | null, b: number | null, less: boolean): { text: string; good: boolean | null } {
  const p = pct(a, b);
  const sign = a === null || b === null || a === b ? '' : a > b ? '▲' : '▼';
  return { text: p === null ? sign || '—' : `${sign}${Math.abs(p)}%`, good: sign === '' ? null : (a! > b!) !== less };
}
export const rankMove = (a: number | null | undefined, b: number | null | undefined) => (!a || !b || a === b ? '' : a < b ? `↑${b - a}` : `↓${a - b}`);

export function showNumber(m: string, v: number | null, t: T): string {
  if (v === null) return '—';
  if (m === 'talk_sec' || m === 'app_sec') return t('{0} min', Math.round(v / 60).toLocaleString('en-IN'));
  if (m === 'avg_call_sec') return t('{0} s', Math.round(v));
  if (m === 'fees') return `৳${Math.round(v).toLocaleString('en-IN')}`;
  return v.toLocaleString('en-IN', { maximumFractionDigits: 1 });
}

export const DEEDS: Record<string, string> = { phone: 'Phone', whatsapp: 'WhatsApp', stage: 'Stage changed', note: 'Note', note_added: 'Note', visit_done: 'Visit done', admitted: 'Admitted', lead: 'Lead' };
/** The server's short words about a record ("phone · connected · 35s"). Notes and stage names are people's own words and stay. */
export function detailText(metric: string, detail: string | null, t: T): string {
  if (!detail || metric === 'followups_done' || metric === 'not_now') return detail ?? '';
  return detail.split(' · ').map((w) => (DEEDS[w] ? t(DEEDS[w]) : OUTCOME[w] ? t(OUTCOME[w]) : /^\d+s$/.test(w) ? t('{0} s', w.slice(0, -1)) : w)).join(' · ');
}
