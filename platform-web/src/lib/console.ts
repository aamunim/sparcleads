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
