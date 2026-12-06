// Small rules of the platform console (spec §8.4), kept apart from the pages so they are tested.

export const STATUS_LABEL: Record<string, string> = {
  trial: 'Trial',
  active: 'Active',
  past_due: 'Past due',
  grace: 'Grace',
  read_only: 'Read-only',
  closing: 'Closing',
  pending_deletion: 'Pending deletion',
  deleted: 'Deleted',
  suspended: 'Suspended',
};

export function statusLabel(status: string): string {
  return STATUS_LABEL[status] ?? status;
}

export function canSuspend(status: string): boolean {
  return !['suspended', 'pending_deletion', 'deleted'].includes(status);
}

/** A short name for /i/<slug>/… from the institution's name: "Green School, Dhaka" → "green-school-dhaka". */
export function slugFromName(name: string): string {
  return name
    .toLowerCase()
    .normalize('NFKD')
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 40)
    .replace(/-+$/g, '');
}

export function inviteUrl(origin: string, path: string): string {
  return new URL(path, origin).toString();
}

// Support inbox (§8.1)

export const TOPIC_STATUS: Record<string, string> = {
  new: '🆕 New',
  seen: '👀 Seen',
  working: '🔧 Working on it',
  done: '✅ Solved',
  wont: "❌ Won't do",
};

export const TOPIC_KIND: Record<string, string> = { bug: '🐞 Problem', idea: '💡 Idea', question: '❓ Question' };

/** The arguments of chat_send for a support reply, or null when there is nothing to send. */
export function supportReplyArgs(form: FormData): { p_chat_user: string; p_body: string; p_reply_to: string | null } | null {
  const user = String(form.get('chat_user') ?? '').trim();
  const body = String(form.get('body') ?? '').trim().slice(0, 4000);
  if (!user || !body) return null;
  const replyTo = String(form.get('reply_to') ?? '').trim();
  return { p_chat_user: user, p_body: body, p_reply_to: replyTo || null };
}

/** Dhaka time for the inbox. */
export function dhakaTime(iso: string | null | undefined): string {
  if (!iso) return '';
  return new Date(iso).toLocaleString('en-GB', { timeZone: 'Asia/Dhaka', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });
}

/** The plan meters the database knows (private.plan_meters, §8.2 item 4). */
export const PLAN_METERS = ['members', 'open_leads', 'branches', 'levels', 'sms_month'] as const;

/** Plan form fields max_<meter> and mode_<meter> to the limits object; an empty max means no limit. */
export function planLimitsFromForm(
  get: (k: string) => string | null,
  meters: readonly string[] = PLAN_METERS,
): Record<string, { max: number | null; mode: 'hard' | 'soft' }> {
  const out: Record<string, { max: number | null; mode: 'hard' | 'soft' }> = {};
  for (const m of meters) {
    const raw = (get(`max_${m}`) ?? '').trim();
    const max = /^\d{1,9}$/.test(raw) ? Number(raw) : null;
    out[m] = { max, mode: get(`mode_${m}`) === 'hard' ? 'hard' : 'soft' };
  }
  return out;
}

/** "leads, sms" to a module list; empty text means every module (null). */
export function modulesFromText(text: string): string[] | null {
  const list = text.split(',').map((m) => m.trim()).filter(Boolean);
  return list.length === 0 ? null : list;
}

/** A support grant's state as a label (§8.4.6). */
export const GRANT_STATE: Record<string, string> = {
  requested: 'Waiting for the Super Admin',
  active: 'Active',
  denied: 'Denied',
  ended: 'Ended',
  expired: 'Expired',
};

/** A Dhaka datetime-local value ("2026-12-06T09:30") to ISO; empty is null. */
export function dhakaLocalToIso(v: string | undefined | null): string | null {
  const s = (v ?? '').trim();
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(s)) return null;
  return `${s}:00+06:00`;
}

/** The announcement editor's fields to the save payload (§8.4.7). */
export function announcementFromForm(getAll: (k: string) => string[]): Record<string, unknown> {
  const one = (k: string) => (getAll(k)[0] ?? '').trim();
  const list = (k: string) => getAll(k).map((x) => x.trim()).filter(Boolean);
  return {
    title_en: one('title_en'),
    title_bn: one('title_bn'),
    body_en: one('body_en'),
    body_bn: one('body_bn'),
    severity: one('severity') || 'info',
    button_label: one('button_label'),
    button_url: one('button_url'),
    push: one('push') === 'on',
    starts_at: dhakaLocalToIso(one('starts_at')),
    ends_at: dhakaLocalToIso(one('ends_at')),
    audience: {
      plans: list('plans'),
      statuses: list('statuses'),
      roles: list('roles'),
      institutions: one('institutions').split(/\s+/).filter((x) => /^[0-9a-f-]{36}$/i.test(x)),
      below_version: one('below_version'),
    },
  };
}

/** Audit rows to CSV (§8.4.9 export). */
export function auditCsv(rows: { at: string; actor: string | null; action: string; institution: string | null; reason: string | null; after: unknown }[]): string {
  const q = (v: unknown) => {
    const s = v == null ? '' : typeof v === 'string' ? v : JSON.stringify(v);
    return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
  };
  return ['at,admin,action,institution,reason,after', ...rows.map((r) => [r.at, r.actor, r.action, r.institution, r.reason, r.after].map(q).join(','))].join('\n');
}

/** Audit page filters to platform_audit_list arguments (§8.4.9). */
export function auditArgs(q: { action?: string; inst?: string; from?: string; to?: string; before?: string }, limit = 50) {
  const date = (v?: string) => (v && /^\d{4}-\d{2}-\d{2}$/.test(v) ? v : undefined);
  const uuid = (v?: string) => (v && /^[0-9a-f-]{36}$/i.test(v) ? v : undefined);
  return {
    p_action: q.action?.trim() || undefined,
    p_institution: uuid(q.inst),
    p_from: date(q.from),
    p_to: date(q.to),
    p_before: q.before && /^\d+$/.test(q.before) ? Number(q.before) : undefined,
    p_limit: limit,
  };
}

/** The coupon form to platform_coupon_save's jsonb (§8.5, D215). Dates are the end of that day in Dhaka. */
export function couponFromForm(get: (k: string) => string | null): Record<string, unknown> {
  const num = (k: string) => {
    const v = (get(k) ?? '').trim();
    return v === '' ? null : Number(v);
  };
  const until = (get('valid_to') ?? '').trim();
  return {
    code: (get('code') ?? '').trim().toUpperCase(),
    kind: get('kind') === 'fixed' ? 'fixed' : 'percent',
    value: num('value'),
    months: num('months'),
    plans: (get('plans') ?? '').split(',').map((s) => s.trim()).filter(Boolean),
    valid_to: until ? `${until}T23:59:59+06:00` : null,
    max_total: num('max_total'),
    new_only: get('new_only') === 'on',
    active: get('active') === 'on',
  };
}
