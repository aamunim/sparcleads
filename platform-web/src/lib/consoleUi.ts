// The console's look and small "smart" rules (D222), kept apart from the pages so they are tested.

import { makeT, type T } from './consoleText';

const plain = makeT('en');

export type Tone = 'info' | 'ok' | 'warn' | 'danger' | 'ai' | 'teal' | 'neutral';

const STATUS_TONE: Record<string, Tone> = {
  trial: 'info',
  active: 'ok',
  past_due: 'danger',
  grace: 'warn',
  read_only: 'warn',
  suspended: 'danger',
  pending_deletion: 'danger',
  closing: 'neutral',
  deleted: 'neutral',
};

export function statusTone(status: string): Tone {
  return STATUS_TONE[status] ?? 'neutral';
}

/** An invoice's pill: overdue open invoices are red. */
export function invoiceTone(status: string, dueAt?: string | null, now: Date = new Date()): Tone {
  if (status === 'paid') return 'ok';
  if (status === 'void') return 'neutral';
  if (status === 'open') return dueAt && new Date(dueAt) < now ? 'danger' : 'info';
  return 'neutral';
}

export function healthTone(health: number): 'ok' | 'warn' | 'danger' {
  return health >= 70 ? 'ok' : health >= 40 ? 'warn' : 'danger';
}

/** A meter's fill level: under 75 % fine, under 95 % close, else full. */
export function meterLevel(used: number, max: number | null | undefined): { pct: number; tone: 'ok' | 'warn' | 'danger' } {
  if (!max || max <= 0) return { pct: 0, tone: 'ok' };
  const pct = Math.min(100, Math.round((used / max) * 100));
  return { pct, tone: pct >= 95 ? 'danger' : pct >= 75 ? 'warn' : 'ok' };
}

/** "Green Valley School" → "GV"; Bangla or other letters keep their first letter. */
export function initials(name: string): string {
  const words = name.trim().split(/[\s,.-]+/).filter(Boolean);
  const first = (w: string) => Array.from(w)[0] ?? '';
  return (words.length >= 2 ? first(words[0]) + first(words[1]) : Array.from(words[0] ?? '?').slice(0, 2).join('')).toUpperCase();
}

/** Polyline points for a sparkline of `values` in a width × height box (flat line when all equal). */
export function sparkPoints(values: number[], width = 120, height = 28, pad = 2): string {
  const v = values.map((x) => Number(x) || 0);
  if (v.length === 0) return '';
  if (v.length === 1) return `0,${height / 2} ${width},${height / 2}`;
  const min = Math.min(...v);
  const max = Math.max(...v);
  const span = max - min || 1;
  return v
    .map((x, i) => {
      const px = (i / (v.length - 1)) * width;
      const py = max === min ? height / 2 : height - pad - ((x - min) / span) * (height - pad * 2);
      return `${Math.round(px * 10) / 10},${Math.round(py * 10) / 10}`;
    })
    .join(' ');
}

/** Change from `then` to `now` as "+8.2 %" / "−3 %"; null when there is nothing to compare. */
export function trend(now: number, then: number | null | undefined): { text: string; dir: 'up' | 'down' | 'flat' } | null {
  if (then == null || !Number.isFinite(then) || then === 0) return null;
  const pct = ((now - then) / Math.abs(then)) * 100;
  if (Math.abs(pct) < 0.05) return { text: '0 %', dir: 'flat' };
  const r = Math.abs(pct) >= 10 ? Math.round(pct) : Math.round(pct * 10) / 10;
  return { text: `${r > 0 ? '+' : '−'}${Math.abs(r)} %`, dir: r > 0 ? 'up' : 'down' };
}

export const taka = (n: number | null | undefined) => `৳${Math.round(Number(n) || 0).toLocaleString('en-IN')}`;

// Navigation: one list for the sidebar and the command palette.
export type NavItem = { href: string; label: string; icon: IconName; badge?: 'support' | 'deletions'; keywords?: string };
export type IconName =
  | 'chart' | 'dashboard' | 'building' | 'plus' | 'download' | 'card' | 'layers' | 'flag' | 'megaphone' | 'box' | 'chat' | 'alert'
  | 'shield' | 'trash' | 'users' | 'settings' | 'search' | 'menu' | 'close' | 'logout' | 'arrow' | 'clock' | 'coin' | 'bolt'
  | 'book';

export const NAV: { title: string; items: NavItem[] }[] = [
  { title: 'Overview', items: [{ href: '/console/dashboard', label: 'Dashboard', icon: 'dashboard', keywords: 'home kpi attention' }] },
  {
    title: 'Customers',
    items: [
      { href: '/console', label: 'Institutions', icon: 'building', keywords: 'schools colleges list' },
      { href: '/console/new', label: 'Create institution', icon: 'plus', keywords: 'new add invite owner' },
    ],
  },
  {
    title: 'Money',
    items: [
      { href: '/console/billing', label: 'Billing & invoices', icon: 'card', keywords: 'payments coupons refunds' },
      { href: '/console/plans', label: 'Plans & credits', icon: 'layers', keywords: 'prices packs limits' },
    ],
  },
  {
    title: 'Product',
    items: [
      { href: '/console/flags', label: 'Feature flags', icon: 'flag', keywords: 'rollout' },
      { href: '/console/announcements', label: 'Announcements', icon: 'megaphone', keywords: 'news banner push' },
      { href: '/console/packs', label: 'Config packs', icon: 'box', keywords: 'templates setup' },
      { href: '/console/help', label: 'Help content', icon: 'book', keywords: 'articles tips tours feedback' },
    ],
  },
  {
    title: 'Support',
    items: [
      { href: '/console/support', label: 'Support inbox', icon: 'chat', badge: 'support', keywords: 'chat messages topics' },
      { href: '/console/crashes', label: 'Crashes', icon: 'alert', keywords: 'errors bugs' },
    ],
  },
  {
    title: 'Safety',
    items: [
      { href: '/console/audit', label: 'Audit log', icon: 'shield', keywords: 'history who' },
      { href: '/console/deletions', label: 'Deletions', icon: 'trash', badge: 'deletions', keywords: 'delete requests approve' },
      { href: '/console/admins', label: 'Admins', icon: 'users', keywords: 'staff roles' },
      { href: '/console/settings', label: 'Settings', icon: 'settings', keywords: 'vat bank gateways break-glass' },
    ],
  },
];

/** The nav item a path belongs to: the longest matching prefix ("/console" only matches itself and institution pages). */
export function activeNav(path: string): string | null {
  const items = NAV.flatMap((g) => g.items.map((i) => i.href));
  if (path === '/console' || path.startsWith('/console/institutions')) return '/console';
  const hit = items.filter((h) => h !== '/console' && (path === h || path.startsWith(`${h}/`))).sort((a, b) => b.length - a.length)[0];
  return hit ?? null;
}

/** Pages whose label or keywords hold every word of the query. */
export function matchNav(query: string, t: T = plain): NavItem[] {
  const words = query.toLowerCase().split(/\s+/).filter(Boolean);
  const all = NAV.flatMap((g) => g.items);
  if (words.length === 0) return all;
  return all.filter((i) => {
    const hay = `${i.label} ${t(i.label)} ${i.keywords ?? ''}`.toLowerCase();
    return words.every((w) => hay.includes(w));
  });
}

// Institution page tabs; server actions send people back to the tab they used.
export const INSTITUTION_TABS = [
  { key: 'overview', label: 'Overview' },
  { key: 'plan', label: 'Plan & usage' },
  { key: 'billing', label: 'Billing' },
  { key: 'credits', label: 'Credits' },
  { key: 'support', label: 'Support access' },
  { key: 'notes', label: 'Notes' },
  { key: 'history', label: 'History' },
  { key: 'danger', label: 'Danger zone' },
] as const;
export type InstitutionTab = (typeof INSTITUTION_TABS)[number]['key'];

export function institutionTab(v: string | null | undefined): InstitutionTab {
  return (INSTITUTION_TABS.find((t) => t.key === v)?.key ?? 'overview') as InstitutionTab;
}

/** Where an institution form's action goes back to: its tab (form field `tab`) and a message. */
export function institutionBack(inst: string, form: FormData | null, msg: string, key: 'msg' | 'pack' = 'msg'): string {
  const raw = form?.get('tab');
  const tab = institutionTab(typeof raw === 'string' ? raw : null);
  const q = new URLSearchParams();
  if (tab !== 'overview') q.set('tab', tab);
  q.set(key, msg);
  return `/console/institutions/${encodeURIComponent(inst)}?${q.toString()}`;
}

// Saved views on the institutions list.
export const INSTITUTION_VIEWS: { key: string; label: string; query: Record<string, string> }[] = [
  { key: 'all', label: 'All', query: {} },
  { key: 'trials', label: 'Trials ending', query: { trial: '1' } },
  { key: 'past_due', label: 'Past due', query: { status: 'past_due' } },
  { key: 'risk', label: 'At risk', query: { health: '40', sort: 'health' } },
  { key: 'new', label: 'Newest', query: { sort: 'created', desc: '1' } },
];

/** The view a query string matches exactly (ignoring page, q and msg), or null for a custom filter. */
export function currentView(q: Record<string, string | undefined>): string | null {
  const keys = Object.entries(q).filter(([k, v]) => v && !['page', 'msg', 'q'].includes(k));
  for (const v of INSTITUTION_VIEWS) {
    const want = Object.entries(v.query);
    if (want.length === keys.length && want.every(([k, val]) => q[k] === val)) return v.key;
  }
  return null;
}

// The dashboard's "Needs attention" list, built only from what the console already reads.
export type AttentionInput = {
  overdue?: { count: number; total: number } | null;
  pastDue?: number | null;
  trialsEnding?: number | null;
  supportUnread?: number | null;
  openTopics?: number | null;
  deletes?: { institution: string | null; mine: boolean; expires_at: string }[];
  gatewayChecks?: number | null;
  cronFailures?: { job: string; failures: number }[];
  tickErrors?: { job: string; id: string | null; name: string | null; n: number }[];
  deadWebhooks?: number | null;
  openCrashes?: number | null;
  smsFailed?: number | null;
  deadWebhooksOf?: Whose[];
  smsFailedOf?: Whose[];
  creditsLow?: { id: string; name: string; kind: string; left: number }[];
};
type Whose = { id: string; name: string; n: number };
export type Attention = {
  key: string; tone: Tone; icon: IconName; title: string; detail: string; href: string; action: string; rank: number;
  /** The institutions it is about, each with its own link (D329). */
  links?: { label: string; href: string }[];
};

export function attentionItems(a: AttentionInput, now: Date = new Date(), t: T = plain): Attention[] {
  const out: Attention[] = [];
  const n = (v: number | null | undefined) => Math.max(0, Number(v) || 0);
  const s = (count: number, one: string, many = `${one}s`) => `${count} ${t(count === 1 ? one : many)}`;
  const whose = (list: Whose[] | undefined, tab: string) =>
    (list ?? []).map((x) => ({ label: `${x.name} (${x.n})`, href: `/console/institutions/${x.id}?tab=${tab}` }));
  const others = (a.deletes ?? []).filter((d) => !d.mine);
  if (others.length) {
    const soon = others.map((d) => new Date(d.expires_at).getTime()).sort((x, y) => x - y)[0];
    const hours = Math.max(0, Math.round((soon - now.getTime()) / 3_600_000));
    out.push({
      key: 'deletes', tone: 'danger', icon: 'trash', rank: 0, href: '/console/deletions', action: t('Decide'),
      title: t('{0} waiting for a second admin', s(others.length, 'delete request')),
      detail: t('{0} · first one expires in {1} h', others.map((d) => d.institution ?? t('Unknown')).slice(0, 3).join(', '), hours),
    });
  }
  if (n(a.gatewayChecks)) {
    out.push({
      key: 'gateway', tone: 'warn', icon: 'coin', rank: 1, href: '/console/billing?status=open', action: t('Check'),
      title: t('{0} to check by hand', s(n(a.gatewayChecks), 'online payment')),
      detail: t('The gateway did not give a clear answer, or the amount did not match'),
    });
  }
  if (n(a.overdue?.count)) {
    out.push({
      key: 'overdue', tone: 'danger', icon: 'card', rank: 2, href: '/console/billing?status=open', action: t('Review'),
      title: t('{0} overdue', s(n(a.overdue?.count), 'invoice')), detail: t('{0} not paid after the due date', taka(a.overdue?.total)),
    });
  }
  if (n(a.pastDue)) {
    out.push({
      key: 'past_due', tone: 'warn', icon: 'clock', rank: 3, href: '/console?status=past_due', action: t('Open list'),
      title: t('{0} past due', s(n(a.pastDue), 'institution')), detail: t('They become read-only if nothing is paid'),
    });
  }
  const low = a.creditsLow ?? [];
  if (low.length) {
    const ids = [...new Set(low.map((x) => x.id))];
    const empty = new Set(low.filter((x) => x.left <= 0).map((x) => x.id)).size;
    out.push({
      key: 'credits', tone: empty ? 'danger' : 'warn', icon: 'coin', rank: 3.5, href: `/console/institutions/${ids[0]}?tab=credits`, action: t('See'),
      title: t('{0} low on credit', s(ids.length, 'institution')),
      detail: empty ? t('{0} with none left, so their SMS or AI waits', empty) : t('They use the platform’s SMS or AI'),
      links: low.slice(0, 5).map((x) => ({
        label: `${x.name} (${t(x.kind === 'sms' ? 'SMS' : 'AI')} ${x.left})`, href: `/console/institutions/${x.id}?tab=credits`,
      })),
    });
  }
  if (n(a.supportUnread)) {
    out.push({
      key: 'support', tone: 'ai', icon: 'chat', rank: 4, href: '/console/support', action: t('Reply'),
      title: s(n(a.supportUnread), 'unread support message'),
      detail: n(a.openTopics) ? t('{0} in the inbox', s(n(a.openTopics), 'open topic')) : t('People are waiting for an answer'),
    });
  }
  if (n(a.trialsEnding)) {
    out.push({
      key: 'trials', tone: 'info', icon: 'clock', rank: 5, href: '/console?trial=1', action: t('Open list'),
      title: t('{0} end in 7 days', s(n(a.trialsEnding), 'trial')), detail: t('A good time to call and help them pick a plan'),
    });
  }
  const cron = (a.cronFailures ?? []).filter((c) => c.failures > 0);
  if (cron.length) {
    out.push({
      key: 'cron', tone: 'danger', icon: 'bolt', rank: 6, href: '/console/audit', action: t('Details'),
      title: t('{0} failing', s(cron.length, 'scheduled job')), detail: cron.map((c) => `${c.job} × ${c.failures}`).join(', '),
    });
  }
  const skipped = a.tickErrors ?? [];
  if (skipped.length) {
    const jobs = [...new Set(skipped.map((x) => x.job))];
    out.push({
      key: 'ticks', tone: 'warn', icon: 'bolt', rank: 6.5, href: '/console', action: t('Find'),
      title: t('{0} skipped someone', s(jobs.length, 'scheduled job')), detail: jobs.join(', '),
      links: skipped.filter((x) => x.id).slice(0, 5).map((x) => ({
        label: `${x.name ?? t('Unknown')} · ${x.job} (${x.n})`, href: `/console/institutions/${x.id}?tab=support`,
      })),
    });
  }
  if (n(a.deadWebhooks)) {
    out.push({
      key: 'webhooks', tone: 'warn', icon: 'bolt', rank: 7, href: '/console', action: t('Find'),
      title: t('{0} gave up in 24 h', s(n(a.deadWebhooks), 'webhook')), detail: t('An institution’s endpoint keeps failing'),
      links: whose(a.deadWebhooksOf, 'support'),
    });
  }
  if (n(a.openCrashes)) {
    out.push({
      key: 'crashes', tone: 'warn', icon: 'alert', rank: 8, href: '/console/crashes', action: t('See'),
      title: s(n(a.openCrashes), 'open crash', 'open crashes'), detail: t('Reported by the Android app'),
    });
  }
  if (n(a.smsFailed)) {
    out.push({
      key: 'sms', tone: 'neutral', icon: 'alert', rank: 9, href: '/console', action: t('Find'),
      title: t('{0} failed to send', s(n(a.smsFailed), 'SMS', 'SMS')), detail: t('Usually a provider balance or sender id problem'),
      links: whose(a.smsFailedOf, 'credits'),
    });
  }
  return out.sort((x, y) => x.rank - y.rank);
}

/** Good morning / afternoon / evening in Dhaka. */
export function greeting(now: Date = new Date()): string {
  const h = Number(now.toLocaleString('en-GB', { timeZone: 'Asia/Dhaka', hour: '2-digit', hour12: false }));
  return h < 5 ? 'Good evening' : h < 12 ? 'Good morning' : h < 17 ? 'Good afternoon' : 'Good evening';
}
