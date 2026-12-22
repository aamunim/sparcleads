import type { IconName, Tone } from './consoleUi';

// The institutions' website (D338): its small rules, kept apart from the pages so they are tested.

export type Membership = {
  institution_id: string; slug: string; name: string; name_bn: string | null; institution_status: string;
  is_account_owner: boolean; role_key: string; membership_status: string;
};
export type Boot = {
  profile: { id: string; full_name: string | null; must_change_password: boolean; last_institution_id: string | null };
  current_institution_id: string | null;
  memberships: Membership[];
};

/** The institutions this person can enter now (as `switch_institution` decides). */
export function enterable(boot: Boot): Membership[] {
  return boot.memberships.filter((m) => m.membership_status === 'active' && m.institution_status !== 'suspended'
    && (m.institution_status !== 'pending_deletion' || m.is_account_owner));
}

/** Where to go without asking: the only one, or the one used last. */
export function defaultInstitution(boot: Boot): string | null {
  const list = enterable(boot);
  if (list.length === 1) return list[0].institution_id;
  return list.find((m) => m.institution_id === boot.profile.last_institution_id)?.institution_id ?? null;
}

export const inBangla = (m: Pick<Membership, 'name' | 'name_bn'>, lang: 'en' | 'bn') => (lang === 'bn' && m.name_bn?.trim()) || m.name;

export const WEB_NAV: { title: string; items: { href: string; label: string; icon: IconName; only?: 'students' | 'discounts' | 'reports' }[] }[] = [
  { title: 'Home', items: [{ href: '/app', label: 'Dashboard', icon: 'dashboard' }] },
  { title: 'Work', items: [{ href: '/app/leads', label: 'Leads', icon: 'users' }, { href: '/app/students', label: 'Students', icon: 'book', only: 'students' }, { href: '/app/discounts', label: 'Discount requests', icon: 'coin', only: 'discounts' }, { href: '/app/reports', label: 'Reports', icon: 'chart', only: 'reports' }] },
];

/** The menu item of a path: the longest that starts it; "/app" only for itself. */
export function activeWebNav(path: string): string | null {
  const hrefs = WEB_NAV.flatMap((g) => g.items.map((i) => i.href));
  return hrefs.filter((h) => path === h || (h !== '/app' && path.startsWith(`${h}/`))).sort((a, b) => b.length - a.length)[0] ?? null;
}

export type HomeSummary = {
  scope: 'team' | 'you'; calls: number; answered: number; talk_sec: number; leads_today: number; admitted_today: number;
  visits_today: number; taken_today: number | null;
};
export type NextCalls = { overdue: number; today: number; tomorrow: number; this_week: number; later: number; not_set: number };

export const NEXT_CALLS: { key: keyof NextCalls; label: string; tone: Tone; chip?: string }[] = [
  { key: 'overdue', label: 'Late', tone: 'danger', chip: 'late' },
  { key: 'today', label: 'Today', tone: 'info', chip: 'today' },
  { key: 'tomorrow', label: 'Tomorrow', tone: 'neutral' },
  { key: 'this_week', label: 'This week', tone: 'neutral' },
  { key: 'later', label: 'Later', tone: 'neutral' },
  { key: 'not_set', label: 'No next call', tone: 'warn', chip: 'no_call' },
];

/** 3725 → [1, 2] hours and minutes; under a minute counts as one when there was any talk. */
export function hoursMinutes(sec: number): [number, number] {
  const min = sec > 0 ? Math.max(1, Math.round(sec / 60)) : 0;
  return [Math.floor(min / 60), min % 60];
}

/** "Chrome, Windows": the name of this browser in the list of signed-in devices. */
export function browserLabel(ua: string): string {
  const browser = /Edg\//.test(ua) ? 'Edge' : /OPR\//.test(ua) ? 'Opera' : /Firefox\//.test(ua) ? 'Firefox'
    : /Chrome\//.test(ua) ? 'Chrome' : /Safari\//.test(ua) ? 'Safari' : 'Browser';
  const os = /Android/.test(ua) ? 'Android' : /iPhone|iPad/.test(ua) ? 'iOS' : /Windows/.test(ua) ? 'Windows'
    : /Mac OS X/.test(ua) ? 'Mac' : /CrOS/.test(ua) ? 'ChromeOS' : /Linux/.test(ua) ? 'Linux' : '';
  return os ? `${browser}, ${os}` : browser;
}

/** What `password_check` found wrong, as a text with its value. */
export function passwordProblem(c: { ok: boolean; problem?: string; min_length?: number; no_reuse_last?: number }): [string, number?] | null {
  if (c.ok) return null;
  if (c.problem === 'short') return ['Your institution asks for at least {0} letters.', c.min_length ?? 8];
  if (c.problem === 'reused') return ['You used this password recently. Choose one different from your last {0}.', c.no_reuse_last ?? 1];
  return ['This password is easy to guess. Choose another.'];
}

/** The error keys of the emailed and texted codes. */
export const CODE_ERROR: Record<string, string> = {
  wrong: 'That code didn\'t work.',
  expired: 'That code is too old. Ask for a new one.',
  locked: 'Too many wrong codes. Wait 15 minutes and try again.',
  too_many: 'Too many codes were sent. Try again later.',
  off: 'Your institution does not use this way.',
  not_ready: 'The code could not be sent. Try another way.',
};

export type Theme = 'auto' | 'light' | 'dark';
export const THEME_COOKIE = 'web_theme';
export const asTheme = (v: string | null | undefined): Theme => (v === 'light' || v === 'dark' ? v : 'auto');
