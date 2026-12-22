import { feeAct } from './webFee';

// Changes to leads from the website (D340): a form becomes one call of the database, kept apart so it is tested.

export type Act = { fn: string; args: Record<string, unknown>; done: string; bulk: boolean };
type Get = { get: (k: string) => string; ids: string[]; timeZone: string };

export const RATINGS = ['hot', 'warm', 'cold'];

/** "2026-12-24T10:30" on the institution's clock, as a moment. Null when it is not a time. */
export function zonedIso(local: string, timeZone: string): string | null {
  const m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})/.exec(local);
  if (!m) return null;
  const want = Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5]);
  const shown = (at: number) => {
    const p = Object.fromEntries(new Intl.DateTimeFormat('en-GB', {
      timeZone, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
    }).formatToParts(new Date(at)).map((x) => [x.type, x.value]));
    return Date.UTC(+p.year, +p.month - 1, +p.day, +p.hour, +p.minute);
  };
  // the clock's distance from UTC, asked again at the answer because of summer time
  let at = want - (shown(want) - want);
  at = want - (shown(at) - at);
  return new Date(at).toISOString();
}

/** The call a form asks for, or the text of what is missing. */
export function actFrom({ get, ids, timeZone }: Get): Act | { error: string } {
  const id = ids[0];
  if (!id) return { error: 'Tick at least one lead.' };
  const many = ids.length > 1 || get('bulk') === '1';
  const note = get('note').trim() || null;
  const at = (k: string): string | null | undefined => (get(k) ? zonedIso(get(k), timeZone) ?? undefined : null);
  switch (get('do')) {
    case 'note':
      return note ? { fn: 'add_lead_note', args: { p_ids: ids, p_text: note }, done: 'Note saved.', bulk: many } : { error: 'Please write the note.' };
    case 'rating': {
      const v = get('value');
      return { fn: 'bulk_set_rating', args: { p_ids: ids, p_rating: RATINGS.includes(v) ? v : null }, done: 'Interest saved.', bulk: many };
    }
    case 'tag_add':
    case 'tag_remove': {
      if (!get('value')) return { error: 'Choose a tag.' };
      const add = get('do') === 'tag_add';
      return { fn: 'bulk_tags', args: { p_ids: ids, p_add: add ? [get('value')] : [], p_remove: add ? [] : [get('value')] }, done: 'Tags saved.', bulk: many };
    }
    case 'give':
      return get('value') ? { fn: 'hand_over_leads', args: { p_lead_ids: ids, p_to: get('value'), p_note: note }, done: 'Handed over.', bulk: many } : { error: 'Choose a person.' };
    case 'stage': {
      if (!get('value')) return { error: 'Choose a stage.' };
      const due = at('due');
      if (due === undefined) return { error: 'Choose a date and time.' };
      return many
        ? { fn: 'bulk_move_lead_stage', args: { p_ids: ids, p_stage_id: get('value'), p_note: note, p_due_at: due }, done: 'Stage changed.', bulk: true }
        : { fn: 'move_lead_stage', args: { p_lead_id: id, p_stage_id: get('value'), p_note: note, p_due_at: due }, done: 'Stage changed.', bulk: false };
    }
    case 'call': {
      const due = at('due');
      if (!due) return { error: 'Choose a date and time.' };
      return { fn: 'schedule_follow_up', args: { p_lead_id: id, p_due_at: due, p_note: note }, done: 'Next call saved.', bulk: false };
    }
    case 'lost': {
      if (!get('reason')) return { error: 'Please choose why.' };
      const revive = at('due');
      if (revive === undefined) return { error: 'Choose a date and time.' };
      return {
        fn: 'mark_lost', done: 'Moved to Not Now.', bulk: false,
        args: {
          p_lead_id: id, p_reason_id: get('reason'), p_note: note, p_revive_at: revive, p_sub_reason_id: get('sub') || null,
          p_competitor_text: get('went').trim() || null,
        },
      };
    }
    case 'reopen':
      return { fn: 'reopen_lead', args: { p_lead_id: id, p_stage_id: get('value') || null, p_note: note }, done: 'Opened again.', bulk: false };
    case 'paper': {
      const status = ['received', 'not_needed'].includes(get('value')) ? get('value') : null;
      return {
        fn: 'set_lead_paper', done: 'Paper saved.', bulk: false,
        args: { p_lead_id: id, p_paper_id: get('paper'), p_row: { status, copy_type: get('copy') === 'original' ? 'original' : 'photocopy', kept_at: get('kept').trim() || null, note } },
      };
    }
    case 'paper_back':
      return { fn: 'set_paper_returned', args: { p_lead_id: id, p_paper_id: get('paper'), p_returned: get('value') === '1' }, done: get('value') === '1' ? 'Handed back.' : 'Marked as back with us.', bulk: false };
    case 'paper_place':
      return { fn: 'set_paper_folder', args: { p_lead_id: id, p_kept_at: get('kept').trim() || null }, done: 'Place saved.', bulk: false };
    case 'paper_file': {
      const accept = get('value') === '1';
      if (!accept && !note) return { error: 'Say what is wrong, so that the applicant can fix it.' };
      return { fn: 'paper_file_review', args: { p_id: get('file'), p_accept: accept, p_reason: accept ? null : note }, done: accept ? 'Paper accepted.' : 'Sent back to the applicant.', bulk: false };
    }
    case 'cancel_admission':
      return note ? { fn: 'cancel_admission', args: { p_lead_id: id, p_reason: note }, done: 'Admission cancelled.', bulk: false } : { error: 'Please write why.' };
    case 'pay_void':
      return note ? { fn: 'void_payment', args: { p_id: get('payment'), p_reason: note }, done: 'Payment is void.', bulk: false } : { error: 'Please write why.' };
    case 'star':
      return { fn: 'star_lead', args: { p_lead_id: id, p_on: get('value') === '1' }, done: get('value') === '1' ? 'Starred.' : 'Star removed.', bulk: false };
    default:
      return feeAct(id, get) ?? { error: 'Choose what to do.' };
  }
}

/** How many a call for several leads changed and left out; hand over lists the left-out ones. */
export function outcome(data: unknown): { done: number; skipped: number; error: string | null } {
  const r = (data ?? {}) as { done?: number; skipped?: number | { message?: string }[]; error?: string | null };
  const list = Array.isArray(r.skipped) ? r.skipped : null;
  return {
    done: Number(r.done) || 0,
    skipped: list ? list.length : Number(r.skipped) || 0,
    error: r.error ?? list?.find((x) => x.message)?.message ?? null,
  };
}

/** Only an address of the leads and students pages, so a form cannot send a person elsewhere. */
export const safeBack = (v: string): string => (/^\/app\/(leads(\/[0-9a-f-]{36}(\/fee)?)?|students|discounts)(\?[^#\\\s]*)?$/i.test(v) ? v : '/app/leads');

/** After the last missing paper the database names the stage that says so; null when there is nothing to tell. */
export function readyStage(data: unknown): { name: string; name_bn: string | null } | null {
  return (data as { ready?: { name: string; name_bn: string | null } | null } | null)?.ready ?? null;
}

/** <institution>/<lead>/<random>.<type>: the only addresses of papers that applicants send. */
export const isPaperPath = (v: string): boolean => /^[0-9a-f-]{36}\/[0-9a-f-]{36}\/[\w-]+\.[a-z0-9]{2,5}$/i.test(v);
