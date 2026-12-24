// The filters behind "More filters" of the leads table (D379): the app's filter sheet (§2.5), one choice each, kept in the address.

export type Pair = [value: string, label: string];
/** The lists whose names are read for the page; the choices of a filter without a list are fixed. */
export type ListKey = 'tags' | 'campaigns' | 'types' | 'branches' | 'departments' | 'reasons' | 'batches';
export type MoreFilter = {
  /** Its name in the address. */
  key: string;
  label: string;
  /** What `leads_list` calls it. */
  arg: string;
  /** The switch in Settings → Lead filters. */
  setting: string;
  choices?: Pair[];
  list?: ListKey;
  /** Also takes two days: "2026-12-01..2026-12-10". */
  days?: boolean;
  /** The server wants a list. */
  many?: boolean;
};

export const MORE: MoreFilter[] = [
  { key: 'next', label: 'Next call', arg: 'next_call', setting: 'next_call', days: true, choices: [
    ['overdue', 'Late'], ['today', 'Today'], ['tomorrow', 'Tomorrow'], ['week', 'Next 7 days'], ['not_set', 'No next call']] },
  { key: 'act', label: 'Activity', arg: 'activity', setting: 'activity', choices: [
    ['called_today', 'Called today'], ['notes_today', 'Note written today'], ['no_answer_3', 'No answer 3 times or more'], ['moved_week', 'Stage changed in 7 days'],
    ['not_called_week', 'Not called in 7 days']] },
  { key: 'ai', label: 'AI chance', arg: 'ai_levels', setting: 'ai_chance', many: true, choices: [['hot', 'Hot'], ['warm', 'Warm'], ['cold', 'Cold']] },
  { key: 'tag', label: 'Tag', arg: 'tag_ids', setting: 'tags', list: 'tags', many: true },
  { key: 'branch', label: 'Branch', arg: 'branch_ids', setting: 'branch', list: 'branches', many: true },
  { key: 'dept', label: 'Department', arg: 'department_ids', setting: 'department', list: 'departments', many: true },
  { key: 'campaign', label: 'Campaign', arg: 'campaign_ids', setting: 'campaign', list: 'campaigns', many: true },
  { key: 'type', label: 'Lead type', arg: 'lead_type_ids', setting: 'lead_type', list: 'types', many: true },
  { key: 'added', label: 'Added', arg: 'added', setting: 'added', days: true, choices: [
    ['today', 'Today'], ['7d', 'Last 7 days'], ['30d', 'Last 30 days'], ['month', 'This month']] },
  { key: 'touched', label: 'Last contacted', arg: 'last_contacted', setting: 'last_contacted', days: true, choices: [
    ['never', 'Never'], ['today', 'Today'], ['7d', 'Last 7 days'], ['no_7d', 'Not in 7 days'], ['no_30d', 'Not in 30 days']] },
  { key: 'by', label: 'Reach by', arg: 'contact_by', setting: 'contact_by', choices: [
    ['has_phone', 'Has a phone'], ['wa_only', 'WhatsApp only'], ['wa_number', 'Has a WhatsApp number'], ['wa_username', 'Has a WhatsApp username']] },
  { key: 'visit', label: 'Campus visit', arg: 'visit', setting: 'visit', days: true, choices: [
    ['planned', 'Planned'], ['today', 'Today'], ['overdue', 'Late'], ['visited', 'Visited'], ['missed', 'Did not come'], ['never', 'Never planned']] },
  { key: 'papers', label: 'Papers', arg: 'papers', setting: 'papers', choices: [
    ['all', 'All received'], ['missing', 'Some missing'], ['none', 'None yet'], ['originals', 'Originals with us'], ['no_place', 'Place not written']] },
  { key: 'fee', label: 'Fee', arg: 'fee', setting: 'fee', choices: [
    ['negotiating', 'Negotiating'], ['discount_waiting', 'Discount waiting'], ['discount_given', 'Discount given'], ['final', 'Final fee (admitted)'], ['none', 'No fee talk yet'],
    ['paid', 'Paid in full']] },
  { key: 'admitted', label: 'Admitted', arg: 'admitted', setting: 'admitted', days: true, choices: [
    ['this_month', 'This month'], ['last_month', 'Last month'], ['30d', 'Last 30 days'], ['year', 'This year']] },
  { key: 'batch', label: 'Batch', arg: 'batch_ids', setting: 'batch', list: 'batches', many: true },
  { key: 'reason', label: 'Not Now reason', arg: 'lost_reason_ids', setting: 'not_now_reason', list: 'reasons', many: true },
];
export const MORE_KEYS = MORE.map((f) => f.key);

const ACTIVITY: Record<string, Record<string, unknown>> = {
  called_today: { kind: 'call', when: 'today' },
  notes_today: { kind: 'note', when: 'today' },
  no_answer_3: { kind: 'call', outcome: 'no_answer', when: '30d', min: 3 },
  moved_week: { kind: 'stage', when: '7d' },
  not_called_week: { kind: 'call', when: '7d', not: true },
};

const day = (s: string) => /^\d{4}-\d{2}-\d{2}$/.test(s) && !Number.isNaN(Date.parse(s)) && new Date(s).toISOString().slice(0, 10) === s;

/** The two days of "2026-12-01..2026-12-10", the earlier one first; null for anything else. */
export function daysOf(v: string | undefined): { from: string; to: string } | null {
  const [a, b, more] = (v ?? '').split('..');
  if (!b || more !== undefined || !day(a) || !day(b)) return null;
  return a <= b ? { from: a, to: b } : { from: b, to: a };
}

const ID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

/** What the server is asked for with this choice; undefined when it is not one. */
export function moreValue(f: MoreFilter, v: string | undefined): unknown {
  if (!v) return undefined;
  if (f.list ? !ID.test(v) : !f.choices?.some(([k]) => k === v)) return f.days ? daysOf(v) ?? undefined : undefined;
  if (f.arg === 'activity') return ACTIVITY[v];
  return f.many ? [v] : v;
}

export const moreInUse = (q: Record<string, string | undefined>) => MORE.filter((f) => moreValue(f, q[f.key]) !== undefined);

/** `lead_filter_settings`: what an admin switched off for everybody, and the order. Without an answer everything is offered. */
export function filterSettings(value: unknown): { off: Set<string>; order: string[] } {
  const fields = (value as { fields?: { key: string; enabled: boolean }[] } | null)?.fields ?? [];
  return { off: new Set(fields.filter((f) => !f.enabled).map((f) => f.key)), order: fields.map((f) => f.key) };
}

/** The filters to offer, in the institution's order. One that is in use stays, so that it can be taken off. */
export function moreOffered(s: { off: Set<string>; order: string[] }, q: Record<string, string | undefined>, has: (list: ListKey) => boolean): MoreFilter[] {
  const at = (f: MoreFilter) => { const i = s.order.indexOf(f.setting); return i < 0 ? Infinity : i; };
  return MORE.filter((f) => q[f.key] || (!s.off.has(f.setting) && (!f.list || has(f.list)))).sort((a, b) => (at(a) === at(b) ? 0 : at(a) - at(b)));
}
